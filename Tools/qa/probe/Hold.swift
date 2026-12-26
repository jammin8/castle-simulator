import Cocoa
import SceneKit
@testable import vesper

@MainActor
enum Lab {
  static let watch = Watch()

  static var steps: [Double] = []
  static var launched = 0.0

  static func warm(_ g: Game, _ seconds: Double = 20) async {
    await play(g, max(0, launched + seconds - CACurrentMediaTime()))
    say(String(format: "counting from %.0f s after launch; shaders built until now: %d", CACurrentMediaTime() - launched, Builds.during(0, CACurrentMediaTime()).count))
  }

  static func launch(hidden: Bool = false, _ script: @escaping @MainActor (Game) async -> Void) {
    if hidden { UserDefaults.standard.set(true, forKey: "night in a window") }
    let app = NSApplication.shared
    #if DIARY
    if Stand.flag("diary") == nil { try? FileManager.default.removeItem(at: Game.diary) }
    #endif
    let g = Game()
    app.setActivationPolicy(hidden ? .prohibited : .regular)
    #if PACE
    if hidden {
      g.pace = Pace { [weak g] _ in
        let t = CACurrentMediaTime()
        g?.tick()
        steps.append((CACurrentMediaTime() - t) * 1000)
        #if FILM && JOINED
        if let g { Reel.mark(g) }
        #endif
      }
    }
    #endif
    app.delegate = g
    g.sound.volume = 0
    watch.game = g
    watch.begin()
    let t = CACurrentMediaTime()
    launched = t
    Builds.watch()
    NotificationCenter.default.addObserver(forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: nil) { _ in
      Lab.ready(g, hidden) {
        say(String(format: "launched in %.2f s, %.0f MB", CACurrentMediaTime() - t, megabytes()))
        #if PACE
        watch.follow(g.pace)
        #endif
        g.field.delegate = watch
        if hidden {
          g.window.alphaValue = 0
          g.window.ignoresMouseEvents = true
          g.window.orderBack(nil)
        }
        Task { @MainActor in
          await wait(3)
          await script(g)
          watch.note = "end"
          watch.report()
          say(String(format: "PEAK memory %.0f MB", Double(footprintPeak()) / 1_048_576))
          watch.end()
          say("DONE")
          exit(0)
        }
      }
    }
    app.run()
  }

  static func ready(_ g: Game, _ hidden: Bool, _ then: @escaping @MainActor () -> Void) {
    if hidden { g.window?.alphaValue = 0; g.window?.ignoresMouseEvents = true }
    DispatchQueue.main.async {
      #if CURTAIN
      guard g.hud != nil, g.field != nil, g.field.superview != nil else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { ready(g, hidden, then) }
        return
      }
      #endif
      then()
    }
  }

  static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

  static var stolen = 0
  static func play(_ g: Game, _ seconds: Double) async {
    let end = CACurrentMediaTime() + seconds
    while CACurrentMediaTime() < end {
      if g.paused { g.paused = false; stolen += 1 }
      await wait(min(0.05, max(0.001, end - CACurrentMediaTime())))
    }
  }

  static let chip = MTLCreateSystemDefaultDevice()
  static func shares() -> (graphics: Double, program: Double) {
    var s = malloc_statistics_t()
    malloc_zone_statistics(nil, &s)
    return (Double(chip?.currentAllocatedSize ?? 0) / 1_048_576, Double(s.size_in_use) / 1_048_576)
  }
  static func nodes(_ n: SCNNode) -> Int { 1 + n.childNodes.reduce(0) { $0 + nodes($1) } }

  static func level(_ g: Game) -> String {
    for e in g.field.parts?.entries ?? [] where e.name == "Governor" {
      for c in Mirror(reflecting: e.part).children where c.label == "governor" {
        guard let governor = c.value as? Governor else { continue }
        var tier = "?", heard = "?"
        for v in Mirror(reflecting: governor).children { if v.label == "tier" { tier = "\(v.value)" }; if v.label == "renderSampleCount" { heard = "\(v.value)" } }
        return "quality step \(tier), governor heard \(heard)"
      }
    }
    return "no governor"
  }

  static func line(_ g: Game, _ name: String, _ m: Int, _ b: Int) {
    let p = watch.pace(since: m), w = watch.busyPace(since: b)
    say(String(format: "%@ | sim %.0f s | %.1f fps, frame p50 %.1f p95 %.1f worst %.0f ms, %d late | main p50 %.1f p95 %.1f worst %.0f ms | %.0f MB | nodes %d",
      name, g.elapsed, p.fps, p.p50, p.p95, p.worst, p.late, w.p50, w.p95, w.worst, megabytes(), nodes(g.field.world.rootNode)))
  }

  static func cycle() {
    launch { @MainActor g in
      let rounds = Int(Stand.number("rounds", 3))
      watch.note = "menu"
      var m = watch.mark(), b = watch.busyMark()
      await wait(2)
      line(g, "menu", m, b)
      var sizes: [Double] = []
      for r in 0..<rounds {
        for side in [true, false] {
          for d in 0...2 {
            watch.note = "restart \(side ? "attack" : "defend") \(d)"
            m = watch.mark(); b = watch.busyMark()
            g.difficulty = d
            let t = CACurrentMediaTime()
            g.start(side)
            let took = (CACurrentMediaTime() - t) * 1000
            g.paused = false
            g.speed = [1.0, 2, 4][d]
            let from = g.elapsed, at = CACurrentMediaTime()
            await play(g, 1.6)
            let rate = (g.elapsed - from) / (CACurrentMediaTime() - at)
            line(g, String(format: "round %d %@ difficulty %d, start took %.0f ms, asked %.0fx got %.2fx", r, side ? "attack" : "defend", d, took, g.speed, rate), m, b)
          }
        }
        sizes.append(megabytes())
      }
      if sizes.count > 1 { say(String(format: "MEMORY growth a restart: %.1f MB (rounds: %@)", (sizes.last! - sizes[0]) / Double(6 * (sizes.count - 1)), sizes.map { String(format: "%.0f", $0) }.joined(separator: " "))) }
      watch.note = "to menu"
      g.hud.openMenu()
      await wait(1)
      say("times the game paused itself because another window took over:", stolen)
    }
  }

  static func restarts() {
    launch { @MainActor g in
      let count = Int(Stand.number("count", 5)), hold = Stand.number("hold", 7)
      await warm(g)
      var frozen = 0
      for r in 0..<count {
        let side = r % 2 == 0
        g.difficulty = r % 3
        watch.note = "start \(r + 1)"
        let m = watch.mark(), b = watch.busyMark(), t = CACurrentMediaTime()
        g.start(side)
        let took = (CACurrentMediaTime() - t) * 1000
        g.paused = false
        let from = g.elapsed
        await play(g, hold)
        let p = watch.pace(since: m)
        if p.worst > 500 { frozen += 1 }
        let built = Builds.during(t, CACurrentMediaTime())
        if !built.isEmpty { say("  shaders built after this start: \(built.count): \(Builds.tell(built))") }
        line(g, String(format: "start %d %@ difficulty %d took %.0f ms, longest still picture %.0f ms, battle ran %.1f s in %.0f s", r + 1, side ? "attack" : "defend", g.difficulty, took, p.worst, g.elapsed - from, hold), m, b)
      }
      say("RESTARTS with a picture still for over half a second: \(frozen) of \(count)")
    }
  }

  static func night() {
    Watch.limit = 0.25
    Watch.stop = 0.25
    watch.freezable()
    launch(hidden: Stand.flag("shown") == nil) { @MainActor g in
      let limit = Stand.number("seconds", 3300)
      #if FILM && JOINED
      let reel = Stand.flag("reel") != nil
      if reel {
        await Reel.watchSiege(g, minute: Stand.number("minute", 0))
        Reel.begin(g, "watch")
      }
      #else
      let reel = false
      #endif
      if !reel {
        Stand.night(g, attacking: Stand.flag("defend") == nil, seed: UInt64(Stand.number("seed", 7)), minute: Stand.number("minute", 0), difficulty: Int(Stand.number("difficulty", 1)))
      #if FILM
        if Stand.flag("still") == nil { g.watching = true; g.filming = true }
      #endif
      }
      g.speed = Stand.number("speed", 1)
      var active = 0.0, heat = [ProcessInfo.ThermalState.nominal: "cool", .fair: "warm", .serious: "hot", .critical: "critical"], memory: [Double] = [], minute = 0, stopped = 0, onBuilds = 0, worst = 0.0
      heat[.nominal] = "cool"
      var split: [(minute: Int, graphics: Double, program: Double)] = []
      @MainActor func minuteOf(_ seconds: Double, _ name: String) async {
        watch.note = name
        steps.removeAll(keepingCapacity: true)
        let m = watch.mark(), start = CACurrentMediaTime()
        var spent = 0.0, last = CACurrentMediaTime()
        while spent < seconds {
          if g.paused { g.paused = false; stolen += 1 }
          await wait(0.1)
          #if FILM && JOINED
          Reel.beat(g)
          #endif
          let now = CACurrentMediaTime()
          spent += min(0.5, now - last)
          last = now
          for s in watch.newStops() {
            stopped += 1
            let built = Builds.during(s.when, s.when + s.length)
            if !built.isEmpty { onBuilds += 1 }
            worst = max(worst, s.length)
            let at = g.elapsed - (CACurrentMediaTime() - s.when) * g.speed, after = watch.sinceThaw(s.when)
            #if FILM && JOINED
            let seen = Reel.view(at: s.when)
            #else
            let seen = ""
            #endif
            DispatchQueue.global(qos: .utility).async {
              var t = String(format: "STOP at minute %.1f (battle %.0f s): no new picture for %.2f s%@%@\n", at / 60, at, s.length, seen, after.map { $0 < 5 ? String(format: " (%.1f s after a pause by the test itself)", $0) : "" } ?? "")
              t += built.isEmpty ? "  no shader build in it\n" : "  SHADER BUILD: \(Builds.tell(built))\n"
              t += "  main: \(Watch.told(s.main).prefix(400))"
              t += "\n" + Watch.summed(s.looks)
              if !s.draw.isEmpty { t += "\n  drawing: \(Watch.told(s.draw).prefix(400))" }
              say(t)
            }
          }
        }
        active += spent
        let p = watch.pace(since: m)
        memory.append(megabytes())
        let kinds = shares()
        split.append((minute, kinds.graphics, kinds.program))
        say(String(format: "  memory of %@: graphics %.0f MB, program %.0f MB, all %.0f MB", name, kinds.graphics, kinds.program, megabytes()))
        #if PACE && FILM && JOINED
        if minute < 1 { say("  pace counted \(g.pace.read()) pictures, ran \(g.pace.turns) updates; drawables \(Grab.shared.offered); calls heard: \(watch.calls.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))") }
        #endif
        say(String(format: "%@ | battle %.0f s | %.0f MB | step p50 %.1f p95 %.1f worst %.1f ms of %d, %.1f steps/s, %.2f a picture | %.1f pictures/s, gap p50 %.0f p95 %.0f worst %.0f ms | %@ | nodes %d | alive %d | shaders built %d | %@",
          name, g.elapsed, megabytes(), pct(steps, 0.5), pct(steps, 0.95), steps.max() ?? 0, steps.count, Double(steps.count) / max(0.1, spent), Double(steps.count) / Double(max(1, p.frames)), p.fps, p.p50, p.p95, p.worst,
          heat[ProcessInfo.processInfo.thermalState] ?? "?", nodes(g.field.world.rootNode), g.battle.units.filter { $0.hp > 0 }.count, Builds.during(start, CACurrentMediaTime()).count, level(g)))
      }
      await minuteOf(20, "first 20 s")
      memory.removeAll()
      stopped = 0; onBuilds = 0; worst = 0
      while active < limit, g.siege?.winner == nil {
        minute += 1
        await minuteOf(Stand.number("each", 60), "minute \(minute)")
      }
      let first = memory.first ?? 0, middle = memory.isEmpty ? 0 : memory[memory.count / 2], end = memory.last ?? 0
      let from = max(0, min(5, memory.count - 2)), tail = Array(memory[from...]), n = Double(tail.count)
      let mx = (n - 1) / 2, my = tail.reduce(0, +) / max(1, n)
      let slope = tail.enumerated().reduce(0) { $0 + (Double($1.offset) - mx) * ($1.element - my) } / max(1, tail.indices.reduce(0) { $0 + (Double($1) - mx) * (Double($1) - mx) })
      say(String(format: "NIGHT winner %@ at battle %.0f s after %.0f s | memory start %.0f, middle %.0f, end %.0f MB, from minute %d on %+.2f MB a minute | stops over 0.25 s after the first 20 s: %d, %d of them on a shader build, worst %.2f s | game paused itself %d times",
        g.siege?.winner.map { "\($0)" } ?? "none", g.elapsed, active, first, middle, end, from + 1, slope, stopped, onBuilds, worst, stolen))
      if let a = split.first(where: { $0.minute == 10 }), let b = split.last(where: { $0.minute <= 45 && $0.minute > 10 }) {
        say(String(format: "MEMORY from minute 10 to %d: graphics %+.0f MB, program %+.0f MB", b.minute, b.graphics - a.graphics, b.program - a.program))
      }
      #if FILM && JOINED
      if reel {
        if g.siege?.winner != nil { await minuteOf(25, "after the end") }
        Reel.on = false
        Reel.save("watch")
        return
      }
      #endif
      if g.siege?.winner != nil {
        await minuteOf(20, "after the end")
        g.start(true)
        await minuteOf(30, "new battle after the night")
      }
    }
  }

  static func windows() {
    launch { @MainActor g in
      Stand.night(g, seed: 7, minute: 6)
      let w = g.window!
      @MainActor func size(_ name: String, _ width: Double, _ height: Double) async {
        watch.note = "size \(name)"
        let m = watch.mark(), b = watch.busyMark()
        w.setContentSize(NSSize(width: width, height: height))
        await play(g, 2)
        line(g, "\(name) got \(Int(g.field.bounds.width))x\(Int(g.field.bounds.height)) hud \(Int(g.hud.bounds.width))x\(Int(g.hud.bounds.height))", m, b)
      }
      await size("smallest", 960, 620)
      await size("below smallest", 500, 300)
      await size("wide", 1700, 620)
      await size("tall", 960, 1000)
      await size("usual", 1420, 860)
      watch.note = "live resize"
      var m = watch.mark(), b = watch.busyMark()
      for i in 0..<60 {
        w.setContentSize(NSSize(width: 1000 + Double(i % 30) * 14, height: 640 + Double(i % 30) * 8))
        await wait(0.02)
      }
      line(g, "live resize", m, b)
      if Stand.flag("full") != nil {
        watch.note = "full screen"
        m = watch.mark(); b = watch.busyMark()
        w.toggleFullScreen(nil)
        await play(g, 4)
        line(g, "full screen \(Int(g.field.bounds.width))x\(Int(g.field.bounds.height))", m, b)
        w.toggleFullScreen(nil)
        await play(g, 3)
        say("back to", Int(g.field.bounds.width), Int(g.field.bounds.height))
      }
      watch.note = "miniaturize"
      g.paused = false
      var from = g.elapsed
      w.miniaturize(nil)
      await wait(2.5)
      say("miniaturized: game paused", g.paused, "went on", g.elapsed - from, "s")
      w.deminiaturize(nil)
      await wait(1.5)
      say("back from the Dock: paused", g.paused)
      watch.note = "hide"
      g.paused = false
      from = g.elapsed
      NSApp.hide(nil)
      await wait(2)
      say("hidden: game paused", g.paused, "went on", g.elapsed - from, "s")
      NSApp.unhide(nil)
      await wait(1)
      watch.note = "sleep notices"
      g.paused = false
      from = g.elapsed
      let c = NSWorkspace.shared.notificationCenter
      c.post(name: NSWorkspace.screensDidSleepNotification, object: NSWorkspace.shared)
      c.post(name: NSWorkspace.willSleepNotification, object: NSWorkspace.shared)
      await wait(1.5)
      say("sleep notice (posted, not real sleep): game paused", g.paused, "went on", g.elapsed - from, "s")
      c.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)
      c.post(name: NSWorkspace.screensDidWakeNotification, object: NSWorkspace.shared)
      await wait(1)
      watch.note = "lost focus"
      g.paused = false
      from = g.elapsed
      g.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
      await wait(1)
      say("focus lost, window still in view: game paused", g.paused, "went on", g.elapsed - from, "s")
      await play(g, 1)
    }
  }

  static func steady() {
    launch(hidden: true) { @MainActor g in
      Stand.night(g, seed: 7, minute: Stand.number("minute", 6))
      await warm(g)
      let m = watch.mark(), t = CACurrentMediaTime()
      steps.removeAll(keepingCapacity: true)
      await play(g, Stand.number("seconds", 15))
      let p = watch.pace(since: m), built = Builds.during(t, CACurrentMediaTime())
      say(String(format: "STEADY %.1f pictures/s over %.0f s, gap p50 %.0f p95 %.0f worst %.0f ms, step p50 %.1f p95 %.1f ms, %.0f MB, shaders built %d", p.fps, p.seconds, p.p50, p.p95, p.worst, pct(steps, 0.5), pct(steps, 0.95), megabytes(), built.count))
      if !built.isEmpty { say("  \(Builds.tell(built))") }
    }
  }

  static func smooth() {
    launch { @MainActor g in
      Stand.night(g, seed: 7, minute: 6)
      await warm(g)
      if Stand.flag("lump") != nil {
        g.timer?.invalidate()
        let t = Timer(timeInterval: 1 / 60, repeats: true) { _ in
          SCNTransaction.begin()
          SCNTransaction.disableActions = true
          g.tick()
          SCNTransaction.commit()
        }
        g.timer = t
        RunLoop.main.add(t, forMode: .common)
        say("trial: one transaction round the whole tick")
      }
      let f = g.field!
      for (name, speed, sim) in [("camera flying, 1x", 1.0, true), ("camera flying, 4x", 4, true)] {
        f.fly(CameraPose(x: -40, z: 40, rise: 3, angle: 0, pitch: 0.5, distance: 80))
        g.speed = speed
        _ = sim
        watch.note = name
        g.flight.press(2)
        await play(g, 0.8)
        let m = watch.mark(), b = watch.busyMark(), ticks = g.frames, at = CACurrentMediaTime()
        await play(g, 2.5)
        say(String(format: "%@: game updates %.1f a second", name, Double(g.frames - ticks) / (CACurrentMediaTime() - at)))
        g.flight.release(2)
        line(g, name, m, b)
        let trail = watch.trail(since: m)
        let steps = zip(trail.dropFirst(), trail).map { (($0.0 - $1.0) * 1000, Double(simd_distance($0.1, $1.1))) }
        let usual = pct(steps.map(\.1), 0.5)
        let still = steps.filter { $0.1 < usual * 0.25 }.count, double = steps.filter { $0.1 > usual * 1.7 }.count
        say(String(format: "SMOOTH %@: %d pictures, usual step %.3f m, repeated pictures %d (%.0f%%), double steps %d (%.0f%%)", name, steps.count, usual, still,
          100 * Double(still) / Double(max(1, steps.count)), double, 100 * Double(double) / Double(max(1, steps.count))))
        await play(g, 0.6)
      }
    }
  }
}
