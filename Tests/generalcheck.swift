import AppKit
import Metal
import SceneKit
import simd

@main
struct GeneralCheck {
  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    var bad = 0
    func check(_ name: String, _ ok: Bool, _ more: String = "") { print(ok ? "ok  " : "BAD ", name, more); if !ok { bad += 1 } }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("generalcheck-\(ProcessInfo.processInfo.processIdentifier)")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let bones = General.driven, stand = General.still(.standing), map = General.still(.map)
    func row(_ p: (turn: [simd_float3x3], place: [SIMD3<Float>], joints: [SIMD3<Float>]), _ lift: Float, _ palm: Float) -> [Float] {
      bones.flatMap { b -> [Float] in let q = simd_quatf(p.turn[b]).vector, o = p.place[b]; return [q.x, q.y, q.z, q.w, o.x, o.y + lift, o.z] } + [0, lift, 0, palm, 0.5, 0.5, 0, 0]
    }
    func pack(_ version: UInt32 = 1, cut: Int = 0, spoil: Bool = false) -> Data {
      var clips: [(String, [[Float]], UInt32, SIMD2<Float>)] = [("map", [row(map, 0, 1), row(map, 0.1, 1), row(map, 0.2, 1)], 1, .zero), ("stand", [row(stand, 0, 0), row(stand, 0.1, 0)], 0, .zero)]
      for i in 0..<9 { clips.append(("point\(i)", [row(map, Float(i), 1)], 0, SIMD2(Float(i % 3 - 1) * 0.5, -0.5 - Float(i / 3) * 0.3))) }
      var d = Data("VRGN".utf8)
      func put<T>(_ v: T) { withUnsafeBytes(of: v) { d.append(contentsOf: $0) } }
      [version, UInt32(clips.count), UInt32(bones.count), UInt32(clips.reduce(0) { $0 + $1.1.count })].forEach { put($0) }
      bones.forEach { put(UInt32($0)) }
      var first = 0
      for c in clips { d.append(Data(c.0.utf8) + Data(count: 24 - c.0.utf8.count)); put(UInt32(first)); put(UInt32(c.1.count)); put(Float(30)); put(c.2); put(c.3.x); put(c.3.y); first += c.1.count }
      for c in clips { for r in c.1 { for v in r { put(spoil ? Float.nan : v) } } }
      return cut > 0 ? d.dropLast(cut) : d
    }
    func read(_ d: Data) -> General.Clips? { let u = folder.appendingPathComponent("general.bin"); try! d.write(to: u); return General.Clips(u) }
    guard let clips = read(pack()) else { print("BAD  the clip file is not read"); exit(1) }
    check("clips are found", clips.clips.count == 11)
    let base = map.place[0].y
    func up(_ f: General.Frame?) -> Float { (f?.place[0].y ?? -99) - base }
    check("between two rows", abs(up(clips.frame("map", 0.5 / 30)) - 0.05) < 1e-4)
    check("a loop wraps without a jump", abs(up(clips.frame("map", 2.5 / 30)) - 0.1) < 1e-4, "\(up(clips.frame("map", 2.5 / 30)))")
    check("a single clip stops at its end", abs((clips.frame("stand", 9)?.place[0].y ?? -99) - stand.place[0].y - 0.1) < 1e-4)
    check("an unknown clip gives nothing", clips.frame("dance", 0) == nil)
    for i in 0..<9 { let m = clips.clips["point\(i)"]!.mark; if abs(up(clips.aimed("point", m, 0)) - Float(i)) > 1e-3 { check("aim \(i)", false, "\(up(clips.aimed("point", m, 0)))") } }
    check("between four aims", abs(up(clips.aimed("point", SIMD2(-0.25, -0.65), 0)) - 2) < 1e-3)
    check("an aim off the map stays at its edge", abs(up(clips.aimed("point", SIMD2(9, -9), 0)) - 8) < 1e-3)
    check("a cut file is refused", read(pack(cut: 4)) == nil)
    check("another version is refused", read(pack(2)) == nil)
    check("broken numbers are refused", read(pack(spoil: true)) == nil)
    check("an empty file is refused", read(Data()) == nil)
    let root = SCNNode(), eye = SCNNode()
    eye.camera = SCNCamera(); eye.camera!.fieldOfView = 40
    let heroes = HeroView(root: root)
    guard let general = heroes.general, let node = root.childNode(withName: "hero-general", recursively: true) else { print("BAD  his bodies are not found"); exit(1) }
    check("three bodies", general.triangles.count == 3 && general.triangles[0] <= 60000 && general.triangles[1] < 9000 && general.triangles[2] < 1100, "\(general.triangles)")
    check("hidden before anyone asks", node.isHidden)
    var clock = 5.0, order = General.Order(at: .zero, toward: SIMD2(0, -1))
    func tick(_ far: Float, _ o: General.Order?) { clock += 1 / 60; eye.simdPosition = SIMD3(0, 1.2, -far * 2); eye.simdLook(at: SIMD3(0, 0.9, 0)); heroes.lens(eye, width: 2560, height: 1600, wall: clock); heroes.command(o, time: clock) }
    func shown() -> [Bool] { (1...3).map { node.childNode(withName: "level-\($0)", recursively: false)!.isHidden == false } }
    tick(2, order)
    check("near body close up", !node.isHidden && shown() == [true, false, false])
    var worst: Float = 0, both = 0, blank = 0, seen = Set<Int>()
    for i in 0..<900 { tick(2 + Float(i) * 0.06, order); let s = general.shares; worst = max(worst, abs(s.reduce(0, +) - 1)); if s.filter({ $0 > 0 }).count > 1 { both += 1 }; if !shown().contains(true) { blank += 1 }; for (k, v) in s.enumerated() where v == 1 { seen.insert(k) } }
    check("soft change, always whole", worst < 0.02 && both > 20 && blank == 0 && seen.count == 3, "off by \(worst), \(both) pictures fading, \(seen.count) levels used")
    var flips = 0, last = general.shares
    for i in 0..<300 { tick(15 + 0.15 * sin(Float(i)), order); if general.shares != last { flips += 1 }; last = general.shares }
    check("no flicker at one distance", flips < 45, "\(flips)")
    tick(2, order)
    let flat = heroes.hands()
    order.act = "stand"; order.since = clock
    for _ in 0..<60 { tick(2, order) }
    let closed = heroes.hands()
    check("flat hand on the map, closed hand standing", flat.1 > 0.9 && flat.0 < 0.01 && closed.0 > 0.9 && closed.1 < 0.01, "\(flat) \(closed)")
    order.at.x = .nan
    tick(2, order)
    check("a broken place hides him", node.isHidden)
    order.at.x = 0
    tick(2, order); tick(2, nil)
    check("no order, no general", node.isHidden)
    print(bad == 0 ? "ALL GOOD" : "\(bad) BAD")
    exit(bad == 0 ? 0 : 1)
  }
}
