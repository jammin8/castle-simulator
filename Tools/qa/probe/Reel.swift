#if FILM && JOINED
import Cocoa
import CoreImage
import QuartzCore
import SceneKit
import simd
@testable import vesper

final class Grab: @unchecked Sendable {
  static let shared = Grab()
  private let lock = NSLock()
  private let work = DispatchQueue(label: "grab", qos: .utility)
  private var wanted: ((CGImage, [Double]) -> Void)?
  private var asked = 0.0
  private var queue: MTLCommandQueue?
  private var copy: MTLTexture?
  private var context: CIContext?
  private var space: CGColorSpace?
  private(set) var taken = 0
  private(set) var offered = 0
  private(set) var told = ""

  func hook(_ view: SCNView) {
    guard let layer = view.layer as? CAMetalLayer else { say("GRAB: the view has no Metal layer, no pictures"); return }
    layer.framebufferOnly = false
    space = layer.colorspace
    let name = #selector(CAMetalLayer.nextDrawable)
    guard let method = class_getInstanceMethod(object_getClass(layer), name) else { return }
    typealias Next = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
    let old = unsafeBitCast(method_getImplementation(method), to: Next.self)
    let block: @convention(block) (AnyObject) -> AnyObject? = { [weak self] me in
      let d = old(me, name)?.takeUnretainedValue()
      if let d, me === layer { self?.offer(d); Lab.watch.onScreen() }
      return d
    }
    method_setImplementation(method, imp_implementationWithBlock(block))
    Watch.byScreen = true
  }

  func ask(_ done: @escaping (CGImage, [Double]) -> Void) { lock.withLock { wanted = done; asked = CACurrentMediaTime() } }

  private func offer(_ d: AnyObject) {
    guard let drawable = d as? CAMetalDrawable else { return }
    let done: ((CGImage, [Double]) -> Void)? = lock.withLock {
      offered += 1
      guard let w = wanted, !drawable.texture.isFramebufferOnly else { return nil }
      wanted = nil
      return w
    }
    guard let done else { return }
    drawable.addPresentedHandler { [self] d in
      let texture = drawable.texture
      work.async { self.keep(texture, done) }
      _ = d
    }
  }

  private func keep(_ t: MTLTexture, _ done: (CGImage, [Double]) -> Void) {
    autoreleasepool {
      if queue == nil { queue = t.device.makeCommandQueue() }
      if copy == nil || copy!.width != t.width || copy!.height != t.height || copy!.pixelFormat != t.pixelFormat {
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: t.pixelFormat, width: t.width, height: t.height, mipmapped: false)
        shape.usage = [.shaderRead, .pixelFormatView]
        shape.storageMode = .private
        copy = t.device.makeTexture(descriptor: shape)
        if let queue { context = CIContext(mtlCommandQueue: queue, options: [.cacheIntermediates: false]) }
      }
      guard let queue, let copy, let context, let b = queue.makeCommandBuffer(), let e = b.makeBlitCommandEncoder() else { return }
      e.copy(from: t, to: copy)
      e.endEncoding()
      b.commit()
      b.waitUntilCompleted()
      if told.isEmpty { told = "\(t.width)x\(t.height), format \(t.pixelFormat.rawValue), space \(space?.name.map { $0 as String } ?? "none")" }
      let out = CGColorSpace(name: CGColorSpace.sRGB)!
      let plain: [MTLPixelFormat: MTLPixelFormat] = [.bgra8Unorm_srgb: .bgra8Unorm, .rgba8Unorm_srgb: .rgba8Unorm]
      guard let read = plain[copy.pixelFormat].map({ copy.makeTextureView(pixelFormat: $0) }) ?? copy else { return }
      guard let raw = CIImage(mtlTexture: read, options: [.colorSpace: space ?? out]) else { return }
      let k = 640.0 / Double(t.width)
      let small = raw.oriented(.downMirrored).applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: k, kCIInputAspectRatioKey: 1.0])
      guard let picture = context.createCGImage(small, from: small.extent.integral, format: .RGBA8, colorSpace: out) else { return }
      taken += 1
      done(picture, Grab.light(picture))
    }
  }

  static func light(_ p: CGImage) -> [Double] {
    let w = 160, h = max(1, p.height * 160 / max(1, p.width))
    var raw = [UInt8](repeating: 0, count: w * h * 4)
    raw.withUnsafeMutableBytes { b in
      let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      c?.interpolationQuality = .medium
      c?.draw(p, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    func plain(_ v: UInt8) -> Double { let s = Double(v) / 255; return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4) }
    var all = [Double]()
    all.reserveCapacity(w * h)
    for i in 0..<(w * h) { all.append(0.2126 * plain(raw[i * 4]) + 0.7152 * plain(raw[i * 4 + 1]) + 0.0722 * plain(raw[i * 4 + 2])) }
    let s = all.sorted()
    return [all.reduce(0, +) / Double(all.count), s[s.count / 10], s[s.count / 2], s[s.count * 9 / 10]]
  }

  static func write(_ p: CGImage, _ text: String, _ path: String) {
    guard let c = CGContext(data: nil, width: p.width, height: p.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
    c.draw(p, in: CGRect(x: 0, y: 0, width: p.width, height: p.height))
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 15, weight: .bold), .foregroundColor: NSColor.yellow]))
    c.textPosition = CGPoint(x: 6, y: 6)
    CTLineDraw(line, c)
    guard let made = c.makeImage(), let to = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.jpeg" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(to, made, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
    CGImageDestinationFinalize(to)
  }
}

@MainActor
enum Reel {
  struct Tick { var t = 0.0, clock = 0.0, x = 0.0, y = 0.0, z = 0.0, fx = 0.0, fy = 0.0, fz = 0.0, lens = 0.0, cut = 0.0, on = 0.0, holder = 0.0 }
  static var ticks = [Tick]()
  static var count = 0
  static var on = false
  static var folder = ""
  static var log: FileHandle?
  static var began = 0.0
  static var nextSample = 0.0, nextShot = 0.0, lastCut = -99, cutAt = 0.0, number = 0
  static let think = DispatchQueue(label: "reel", qos: .utility)

  static func begin(_ g: Game, _ name: String) {
    folder = Stand.flag("out") ?? "Build/QA/reel"
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    ticks = [Tick](repeating: Tick(t: 1), count: Int(Stand.number("ticks", 420_000)))
    FileManager.default.createFile(atPath: "\(folder)/\(name).csv", contents: nil)
    log = FileHandle(forWritingAtPath: "\(folder)/\(name).csv")
    began = CACurrentMediaTime()
    Grab.shared.hook(g.field)
    #if BEASTS
    Wild.begin(folder)
    #endif
    on = true
  }

  static func mark(_ g: Game) {
    guard on, count < ticks.count else { return }
    let e = g.field.eye, p = e.simdWorldPosition, f = e.simdWorldFront, live = DirectorPart.live
    ticks[count] = Tick(t: CACurrentMediaTime() - began, clock: g.elapsed, x: Double(p.x), y: Double(p.y), z: Double(p.z), fx: Double(f.x), fy: Double(f.y), fz: Double(f.z),
      lens: Double(e.camera?.fieldOfView ?? 48), cut: Double(live?.shot?.cut ?? -1), on: live?.filming ?? false ? 1 : 0, holder: Lab.steps.last ?? -1)
    count += 1
  }

  static func view(at when: Double) -> String {
    guard count > 0 else { return "" }
    let t = when - began
    var i = count - 1
    while i > 0, ticks[i].t > t { i -= 1 }
    let a = ticks[i], b = ticks[min(count - 1, i + 3)]
    return String(format: ", view %.0f, eye %.0f %.0f %.0f%@", a.cut, a.x, a.y, a.z, a.cut != b.cut ? String(format: ", at the cut to view %.0f", b.cut) : "")
  }

  static func save(_ name: String) {
    ticks[..<count].withUnsafeBytes { raw in try? Data(raw).write(to: URL(fileURLWithPath: "\(folder)/\(name).f64")) }
    think.sync {}
    try? log?.close()
    #if BEASTS
    Wild.report()
    #endif
    say("REEL \(count) steps, \(Grab.shared.taken) pictures of the screen (\(Grab.shared.told)), folder \(folder)")
  }

  static func beat(_ g: Game) {
    guard on, !g.menu else { return }
    #if BEASTS
    if Wild.beat(g) { nextShot = 0 }
    #endif
    let now = CACurrentMediaTime() - began, cut = DirectorPart.live?.shot?.cut ?? -1
    if cut != lastCut { lastCut = cut; cutAt = now; nextShot = now + 0.5; nextSample = min(nextSample, now + 0.3) }
    let shoot = now >= nextShot, look = now >= nextSample || shoot
    guard look else { return }
    if now >= nextSample { nextSample = now + 0.5 }
    let e = g.field.eye, p = SIMD3<Double>(e.simdWorldPosition), m = simd_double4x4(SCNMatrix4ToDouble(e.worldTransform)), lens = Double(e.camera?.fieldOfView ?? 48)
    let aspect = Double(g.field.bounds.width / max(1, g.field.bounds.height)), stage = g.field.stage ?? g.after
    var side = [Bool](repeating: false, count: 256)
    for f in stage.figures where f.id < 256 { side[f.id] = f.attacker }
    var men = [(SIMD3<Double>, Double, Bool, Bool)]()
    let ty = tan(lens * .pi / 360), tx = ty * aspect, back = m.inverse
    if let crowd = g.crowd {
      for s in crowd.soldiers {
        let at = SIMD3(Double(s.x), Double(s.y), Double(s.z)), c = back * SIMD4(at + SIMD3(0, 0.9, 0), 1), d = -c.z
        guard d > 0.2, abs(c.x) < tx * d + 0.4, abs(c.y) < ty * d + 0.9 else { continue }
        men.append((at, Double(s.scale) * 1.76, side[Int(s.company)], (6...14).contains(s.action)))
      }
    }
    let clock = g.elapsed, live = DirectorPart.live?.filming ?? false, since = now - cutAt, alive = g.crowd?.soldiers.count ?? 0
    let index = number
    if shoot { number += 1; nextShot = now + 4 }
    let name = String(format: "%04d", index), place = folder
    let out = log
    think.async {
      let r = Reel.judge(p, m, tx, ty, men, stage)
      let line = [now, clock, Double(cut), live ? 1 : 0, since, p.x, p.y, p.z, -m.columns.2.x, -m.columns.2.y, -m.columns.2.z, lens, Double(alive)] + r + [shoot ? Double(index) : -1]
      try? out?.write(contentsOf: (line.map { String(format: "%.4g", $0) }.joined(separator: ",") + "\n").data(using: .utf8)!)
    }
    if shoot {
      let text = String(format: "%@ v%d +%.0fs battle %.0f", name, cut, since, clock)
      Grab.shared.ask { picture, light in
        Grab.write(picture, text + String(format: " light %.4f", light[2]), "\(place)/\(name).jpg")
        try? out?.write(contentsOf: "L,\(index),\(light.map { String(format: "%.5f", $0) }.joined(separator: ","))\n".data(using: .utf8)!)
      }
    }
  }

  nonisolated static func SCNMatrix4ToDouble(_ m: SCNMatrix4) -> simd_double4x4 {
    let f = simd_float4x4(m)
    return simd_double4x4(SIMD4<Double>(f.columns.0), SIMD4<Double>(f.columns.1), SIMD4<Double>(f.columns.2), SIMD4<Double>(f.columns.3))
  }

  nonisolated static func solid(_ p: SIMD3<Double>, _ s: Stage) -> Int {
    if p.y < Double(groundHeight(Float(p.x), Float(p.z))) - 0.05 { return 1 }
    if let w = MotionProbe.insideWall(p.x, p.z, s), p.y < Stage.deck(w, p.x, p.z) { return 2 }
    if let b = MotionProbe.insideHouse(p.x, p.z) {
      let h = Site.buildings[b]
      if p.y < Double(groundHeight(Float(h.at.x), Float(h.at.z))) + h.height { return 3 }
    }
    return 0
  }

  nonisolated static func judge(_ eye: SIMD3<Double>, _ m: simd_double4x4, _ tx: Double, _ ty: Double, _ men: [(SIMD3<Double>, Double, Bool, Bool)], _ s: Stage) -> [Double] {
    let back = m.inverse
    var cells = [Int](repeating: 0, count: 48 * 30), most = 0, tall = 0.0, near = 999.0
    var ours = [Int](repeating: 0, count: 2), seen = [Int](repeating: 0, count: 2), tested = [Int](repeating: 0, count: 2), fights = 0
    let step = max(1, men.count / 140)
    for (i, one) in men.enumerated() {
      let c = back * SIMD4(one.0 + SIMD3(0, one.1 / 2, 0), 1), d = -c.z
      let u = c.x / (tx * d), v = c.y / (ty * d), hw = 0.28 / (tx * d), hh = one.1 / 2 / (ty * d), k = one.2 ? 0 : 1
      ours[k] += 1
      near = min(near, d)
      if d < 6 {
        var mine = 0
        for y in 0..<30 { for x in 0..<48 where abs((Double(x) + 0.5) / 24 - 1 - u) < hw && abs((Double(y) + 0.5) / 15 - 1 - v) < hh { mine += 1; cells[y * 48 + x] = 1 } }
        most = max(most, mine)
      }
      guard i % step == 0 else { continue }
      tested[k] += 1
      let to = one.0 + SIMD3(0, 1.3, 0) - eye, far = simd_length(to), n = max(1, Int(far / 0.8))
      var free = true
      for j in 1..<max(2, n) where free { if solid(eye + to * (Double(j) / Double(n)), s) != 0, Double(j) / Double(n) * far < far - 0.7 { free = false } }
      if free { seen[k] += 1; tall = max(tall, hh); if one.3 { fights += 1 } }
    }
    var wall = 0, soil = 0
    for y in 0..<10 { for x in 0..<16 {
      let ray = m * SIMD4(((Double(x) + 0.5) / 8 - 1) * tx, ((Double(y) + 0.5) / 5 - 1) * ty, -1, 0), way = simd_normalize(SIMD3(ray.x, ray.y, ray.z))
      for j in 1...20 { let hit = solid(eye + way * (Double(j) * 0.35), s); if hit != 0 { if hit == 1 { soil += 1 } else { wall += 1 }; break } }
    } }
    let share = { (k: Int) in Double(ours[k]) * Double(seen[k]) / Double(max(1, tested[k])) }
    let low = eye.y - Double(groundHeight(Float(eye.x), Float(eye.z)))
    return [Double(ours[0]), Double(ours[1]), share(0), share(1), Double(fights), tall, near, Double(most) / 1440, Double(cells.reduce(0, +)) / 1440, Double(wall) / 160, Double(soil) / 160, Double(solid(eye, s)), low]
  }

  static func watchSiege(_ g: Game, minute: Double = 0) async {
    for _ in 0..<150 where !g.hud.controls.contains(where: { $0.id == "watch" }) { g.hud.refresh(); await Lab.wait(0.1) }
    guard let c = g.hud.controls.first(where: { $0.id == "watch" }) else { say("no Watch button in the menu:", g.hud.controls.map(\.id)); return }
    c.run()
    if minute > 0, let s = g.siege {
      #if PRELUDE
      g.prelude = nil
      #endif
      #if MUSTER
      while s.clock < minute * 60, s.winner == nil { s.tick(); g.field.sky.step(s.clock - g.field.sky.elapsed) }
      #else
      while s.clock < minute * 60, s.winner == nil { s.tick() }
      #endif
      _ = s.drain()
      g.after = g.look(at: s)
      g.before = g.after
      g.field.stage = g.after
      g.seen = g.after.time
      #if !MUSTER
      g.field.sky.step(s.clock)
      #endif
      g.field.parts?.reset(g.moment(0))
    }
  }

  static func hand() {
    Lab.launch(hidden: true) { @MainActor g in
      await watchSiege(g, minute: Stand.number("minute", 9))
      begin(g, "hand")
      let h = Hands(g), hud = g.hud!, middle = CGPoint(x: 750, y: 450)
      func finger(_ f: (Finger) -> Void) -> Finger { let e = Finger(); e.at = middle; f(e); return e }
      @MainActor func turn(_ a: Tick, _ b: Tick) -> (Double, Double) {
        (sqrt(pow(a.x - b.x, 2) + pow(a.y - b.y, 2) + pow(a.z - b.z, 2)), acos(min(1, max(-1, a.fx * b.fx + a.fy * b.fy + a.fz * b.fz))) * 180 / .pi)
      }
      @MainActor func worst(_ a: Int, _ b: Int) -> (Double, Double, Double) {
        var m = 0.0, d = 0.0, at = 0.0
        for i in max(1, a)..<max(a + 1, b) { let v = turn(ticks[i - 1], ticks[i]); if v.0 + v.1 / 4 > m + d / 4 { m = v.0; d = v.1; at = ticks[i].t } }
        return (m, d, at)
      }
      let acts: [(String, () async -> Void)] = [
        ("right-drag", {
          h.mouse(.rightMouseDown, middle)
          for i in 1...30 { hud.rightMouseDragged(with: finger { $0.at = CGPoint(x: middle.x + Double(i) * 6, y: middle.y); $0.x = 6 }); await Lab.wait(0.03) }
          h.mouse(.rightMouseUp, CGPoint(x: middle.x + 180, y: middle.y))
        }),
        ("W for a second", { h.key(13, "w"); await Lab.wait(1); h.key(13, "w", down: false) }),
        ("slide", {
          hud.scrollWheel(with: finger { $0.part = .began })
          for _ in 1...30 { hud.scrollWheel(with: finger { $0.part = .changed; $0.x = 6; $0.y = 4 }); await Lab.wait(0.03) }
          hud.scrollWheel(with: finger { $0.part = .ended })
        }),
        ("pinch", {
          hud.magnify(with: finger { $0.part = .began })
          for _ in 1...20 { hud.magnify(with: finger { $0.part = .changed; $0.zoom = 0.02 }); await Lab.wait(0.03) }
          hud.magnify(with: finger { $0.part = .ended })
        }),
        ("one click", { h.tap(middle) }),
        ("Space, 6 s, Space", { h.press(49, " "); let t = CACurrentMediaTime(); while CACurrentMediaTime() - t < 6 { await Lab.wait(0.1) }; h.press(49, " ") }),
        ("Best view button", {
          hud.wake(); hud.refresh()
          for id in ["best", "best"] { if let c = hud.controls.first(where: { $0.id == id }) { c.run(); await Lab.wait(2); hud.wake(); hud.refresh() } else { say("  no button named best:", hud.controls.map(\.id)) } }
        }),
      ]
      let only = Stand.flag("acts").map { $0.split(separator: ",").compactMap { Int($0) } } ?? Array(acts.indices)
      for i in only where acts.indices.contains(i) {
        let t = CACurrentMediaTime()
        while CACurrentMediaTime() - t < 12 { await Lab.play(g, 0.1); beat(g) }
        let from = count, filmed = ticks[count - 1].on == 1, still = ticks[count - 1]
        await acts[i].1()
        let hands = count
        g.paused = false
        let film = ticks[from..<hands].contains { $0.on == 0 }, first = worst(from, min(hands, from + 6)), during = worst(from, hands)
        let go = CACurrentMediaTime(), gave = ticks[count - 1]
        while CACurrentMediaTime() - go < 80, ticks[count - 1].on == 0 { await Lab.play(g, 0.1); beat(g) }
        let back = (from..<count).first { $0 > hands - 1 && ticks[$0].on == 1 } ?? count - 1, waited = ticks[back].t - gave.t
        let drift = turn(gave, ticks[max(from, back - 1)])
        await Lab.play(g, 6)
        let one = worst(back - 1, back + 3), after = worst(back, count)
        let sec = ticks[back..<count].first { $0.t > ticks[back].t + 1 } ?? ticks[count - 1], soon = turn(ticks[max(0, back - 1)], sec)
        say(String(format: "HAND %@: film was on %@, hand took over %@; first pictures moved %.2f m %.1f deg at most, during %.2f m %.1f deg a picture; let go: view drifted %.2f m %.1f deg in %.0f s; film back after %.1f s with %.2f m %.1f deg in one picture, %.1f m %.0f deg in the first second, worst after %.2f m %.1f deg; view number %d to %d",
          acts[i].0, "\(filmed)", "\(film)", first.0, first.1, during.0, during.1, drift.0, drift.1, waited, waited, one.0, one.1, soon.0, soon.1, after.0, after.1, Int(still.cut), Int(ticks[back].cut)))
      }
      save("hand")
    }
  }

  static func gain() {
    Lab.launch(hidden: true) { @MainActor g in
      await watchSiege(g, minute: Stand.number("minute", 8))
      g.filming = false
      begin(g, "gain")
      on = false
      await Lab.play(g, 6)
      for name in ["overview", "gate", "overview", "pass", "field", "walk", "overview", "foot"] {
        guard let v = Game.views.first(where: { $0.name == name }) else { continue }
        g.field.fly(v.pose)
        let t = CACurrentMediaTime()
        var line = [String]()
        for (k, at) in [0.15, 0.5, 1, 1.5, 2, 3, 4, 6, 8, 10].enumerated() {
          await Lab.play(g, max(0.01, t + at - CACurrentMediaTime()))
          let place = "\(folder)/gain-\(String(format: "%02d", number))-\(name)-\(k).jpg", held = Box()
          Grab.shared.ask { p, l in Grab.write(p, String(format: "%@ +%.1f s median %.5f", name, at, l[2]), place); held.light = l }
          for _ in 0..<40 where held.light.isEmpty { await Lab.wait(0.02) }
          line.append(held.light.isEmpty ? "?" : String(format: "%.1fs %.5f/%.4f", at, held.light[2], held.light[0]))
        }
        number += 1
        say("GAIN \(name), median/mean light of the screen picture:", line.joined(separator: "  "))
      }
      say("lens headroom \(LensPart.live?.lens?.headroom ?? -1), screen can show \(g.window.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 0) and now \(g.window.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 0) times white, picture \(Grab.shared.told)")
    }
  }

  final class Box: @unchecked Sendable { var light: [Double] = [] }

  static func sheets() {
    let from = Stand.flag("in") ?? "Build/QA/reel", across = Int(Stand.number("across", 6)), down = Int(Stand.number("down", 5)), wide = Int(Stand.number("wide", 320)), every = Int(Stand.number("every", 1))
    let filter = Stand.flag("only") ?? ""
    let all = ((try? FileManager.default.contentsOfDirectory(atPath: from)) ?? []).filter { $0.hasSuffix(".jpg") && !$0.hasPrefix("sheet") && (filter.isEmpty || $0.hasPrefix(filter)) }.sorted()
    let names = all.enumerated().filter { $0.offset % every == 0 }.map(\.element)
    let tall = wide * 910 / 1500, each = across * down
    for s in 0..<((names.count + each - 1) / each) {
      guard let c = CGContext(data: nil, width: across * wide, height: down * tall, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
      c.interpolationQuality = .high
      for (i, n) in names[(s * each)..<min(names.count, (s + 1) * each)].enumerated() {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: "\(from)/\(n)") as CFURL, nil), let p = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
        c.draw(p, in: CGRect(x: i % across * wide, y: (down - 1 - i / across) * tall, width: wide - 2, height: tall - 2))
      }
      guard let made = c.makeImage(), let to = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(from)/sheet-\(filter)\(String(format: "%02d", s)).jpg") as CFURL, "public.jpeg" as CFString, 1, nil) else { return }
      CGImageDestinationAddImage(to, made, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
      CGImageDestinationFinalize(to)
    }
    say("\(names.count) pictures on \((names.count + each - 1) / each) sheets in \(from)")
  }
}
#endif
