#if BEASTS && FILM && JOINED && PRELUDE
import Cocoa
import SceneKit
@testable import vesper

@MainActor
enum Brawl {
  struct Fight { var at: SIMD3<Float>; var line: Double; var worth: Int; var wall: Bool; var companies: Set<Int> }

  static func fights(_ g: Game) -> (list: [Fight], host: Int, guards: Int, idle: Int, idleCompanies: Set<Int>) {
    let all = g.crowd.map { Array($0.soldiers) } ?? []
    let sides = Dictionary(g.after.figures.map { ($0.id, $0.attacker) }, uniquingKeysWith: { a, _ in a })
    func at(_ s: Crowd.Soldier) -> SIMD3<Float> { SIMD3(s.x, s.y, s.z) }
    func foe(_ s: Crowd.Soldier) -> Crowd.Soldier? {
      guard s.opponentIndex >= 0, Int(s.opponentIndex) < all.count, (4...9).contains(s.action) else { return nil }
      let o = all[Int(s.opponentIndex)]
      return sides[Int(o.company)] != sides[Int(s.company)] && o.scale > 0 && simd_distance(at(s), at(o)) < 2.6 ? o : nil
    }
    let men = all.filter { $0.scale > 0 && sides[Int($0.company)] != nil && $0.flags & (4 | 8 | 16) == 0 }
    let busy = men.filter { foe($0) != nil }
    let host = busy.filter { sides[Int($0.company)] == true }, guards = busy.filter { sides[Int($0.company)] == false }
    let foes = men.filter { sides[Int($0.company)] == false }
    let idle = men.filter { a in sides[Int(a.company)] == true && foe(a) == nil && foes.contains { simd_distance(at(a), at($0)) < 2.6 } }
    var found = [Fight]()
    for a in busy {
      guard let b = foe(a) else { continue }
      let mid = (at(a) + at(b)) / 2, way = at(b) - at(a)
      guard !found.contains(where: { simd_distance($0.at, mid) < 2.5 }) else { continue }
      let near = busy.filter { simd_distance(at($0), mid) < 5 }
      let one = near.filter { sides[Int($0.company)] == true }.count
      found.append(Fight(at: mid, line: Double(atan2(way.x, way.z)), worth: min(one, near.count - one), wall: Double(mid.y) - Double(groundHeight(mid.x, mid.z)) > 1, companies: Set(near.map { Int($0.company) })))
    }
    return (found.sorted { $0.worth > $1.worth }, host.count, guards.count, idle.count, Set(idle.map { Int($0.company) }))
  }

  static func tell(_ g: Game, _ t: String) {
    let f = fights(g)
    say(String(format: "  %@ clock %.1f: %d attackers and %d defenders fighting, %d attackers beside an enemy without a fight %@, places %@", t, g.siege?.clock ?? -1, f.host, f.guards, f.idle, "\(f.idleCompanies.sorted())",
      f.list.prefix(5).map { String(format: "(%.0f, %.0f) %@ worth %d %@", $0.at.x, $0.at.z, $0.wall ? "on a wall" : "ground", $0.worth, "\($0.companies.sorted())") }.joined(separator: "; ")))
    #if AUDIT
    if let c = g.crowd { say("    why: " + c.audit().sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: "; ")) }
    #endif
  }

  static func open(_ g: Game, _ pose: CameraPose) -> Bool {
    let e = pose.eye, eye = SIMD3<Float>(Float(e.x), Float(e.y), Float(e.z)), aim = SIMD3(Float(pose.x), Float(pose.rise), Float(pose.z))
    guard g.field.cameraFloor(e.x, e.z) <= e.y else { return false }
    let ray = simd_normalize(aim - eye), side = simd_normalize(simd_cross(ray, SIMD3(0, 1, 0)))
    for s in g.crowd.map({ Array($0.soldiers) }) ?? [] {
      let p = SIMD3(s.x, s.y + 1.3, s.z), along = simd_dot(p - eye, ray)
      if along > 0, along < Float(pose.distance) - 2.2, simd_length(p - eye - ray * along) < 0.45 { return false }
    }
    func hit(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool {
      !g.field.world.rootNode.hitTestWithSegment(from: SCNVector3(a), to: SCNVector3(b), options: [SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.any.rawValue, SCNHitTestOption.backFaceCulling.rawValue: false]).isEmpty
    }
    for x in [Float(0), 0.8, -0.8] { let to = aim + side * x; if hit(eye, to - simd_normalize(to - eye) * 1) { return false } }
    return !hit(eye, eye + side * 1.2) && !hit(eye, eye - side * 1.2)
  }

  static func picture(_ g: Game, _ path: String) {
    let picture = g.field.snapshot(), size = NSSize(width: 1500, height: 1500 * g.field.bounds.height / g.field.bounds.width)
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current?.imageInterpolation = .high
    picture.draw(in: NSRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
  }

  static func run() {
    Lab.launch(hidden: true) { @MainActor g in
      let folder = Stand.flag("out") ?? "Build/QA/brawl"
      let scenes = (Stand.flag("scenes") ?? "7:20:any:check").split(separator: ",").map { $0.split(separator: ":").map(String.init) }
      for one in scenes where one.count == 4 {
        let seed = UInt64(one[0]) ?? 7, minute = Double(one[1]) ?? 20, want = one[2], out = folder + "/" + one[3]
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        say("BRAWL \(one[3]): seed \(seed) minute \(minute), Attack seat, \(want)")
        Stand.night(g, attacking: true, seed: seed, minute: minute)
        g.filming = false
        g.paused = true
        g.hud.refresh()
        await Lab.wait(0.4)
        tell(g, "laid out and held, as in the smoke tour")
        let begin = g.siege?.clock ?? 0, limit = CACurrentMediaTime() + 60
        var told = begin
        while let s = g.siege, s.clock < begin + Stand.number("wait", 12), CACurrentMediaTime() < limit {
          if g.paused { g.paused = false }
          await Lab.wait(0.03)
          if s.clock > told + 3 { told = s.clock; tell(g, "running") }
        }
        g.paused = true
        await Lab.wait(0.3)
        tell(g, "held")
        let found = fights(g).list.filter { want == "any" || $0.wall == (want == "wall") }
        var views = [(name: String, pose: CameraPose)]()
        for (reach, pitch) in [(4.0, 0.1), (6, 0.12), (9, 0.2), (13, 0.3), (19, 0.4)] {
          search: for f in found.prefix(12) {
            for up in [pitch, pitch + 0.25] {
              for turn in [0, 0.4, -0.4, 0.8, -0.8, 1.3, -1.3, 1.9, -1.9, 2.6, -2.6, 3.1] {
                let pose = CameraPose(x: Double(f.at.x), z: Double(f.at.z), rise: Double(f.at.y) + 1.1, angle: f.line + .pi / 2 + turn, pitch: up, distance: reach)
                guard open(g, pose) else { continue }
                views.append(("fight-\(Int(reach))m", pose))
                say(String(format: "  view %.0f m at (%.0f, %.0f) %@, %d a side within 5 m, companies %@", reach, f.at.x, f.at.z, f.wall ? "on a wall" : "ground", f.worth, "\(f.companies.sorted())"))
                break search
              }
            }
          }
        }
        if views.isEmpty { say("  no clear view of a fight") }
        views += Stills.people(g.field, g.after, g.crowd.map { Array($0.soldiers) } ?? []).map { ("stills-" + $0.name, $0.pose) }
        for v in views {
          g.field.fly(v.pose)
          await Lab.wait(1.2)
          picture(g, out + "/" + v.name + ".png")
        }
        say("  gates \((g.siege?.night.gates ?? []).map { String(format: "%.2f", $0) })")
      }
    }
  }
}
#endif
