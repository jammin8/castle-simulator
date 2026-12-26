import AVFoundation
import Cocoa
@testable import vesper

enum Listen {
  final class Tape {
    let g: Game
    let block: AVAudioPCMBuffer
    let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    var file: AVAudioFile?
    init(_ g: Game) throws {
      self.g = g
      block = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800)!
      if Stand.flag("noscore") == nil { g.sound.attachPlayback { [score = g.score] engine, bus, rate in try score.attach(engine: engine, bus: bus, rate: rate) } }
      g.sound.onMix { [score = g.score] tension, duck, active in score.mix(tension: tension, duck: duck, active: active) }
      try g.sound.offlineStart(solo: Int(Stand.number("solo", 0)))
    }
    func open(_ name: String) throws {
      var s = format.settings
      s[AVLinearPCMIsNonInterleaved] = false
      try FileManager.default.createDirectory(atPath: Stand.out, withIntermediateDirectories: true)
      file = try AVAudioFile(forWriting: URL(fileURLWithPath: Stand.out + "/" + name + ".wav"), settings: s)
    }
    func close() { file = nil }
    func roll() throws {
      block.frameLength = 800
      try g.sound.render(block)
      try file?.write(from: block)
    }
  }

  static func run() throws {
    let g = Stand.headless()
    let seed = UInt64(Stand.number("seed", 7))
    Stand.night(g, seed: seed, minute: Stand.number("minute", 6))
    let siege = g.siege!
    var waited = 0
    while g.look(at: siege).figures.filter({ $0.shown && $0.fighting }).count < 6, siege.winner == nil, waited < 60 * 60 * 40 {
      siege.tick()
      waited += 1
    }
    g.after = g.look(at: siege)
    g.before = g.after
    g.mirror(g.after)
    g.field.lastSync = -1
    g.field.show(g.after, g.battle)
    let tape = try Tape(g)
    let dt = 1.0 / 60
    var rain: Double? = 0.0, room = false
    var spent = [Double](), heard: [UInt8: Int] = [:]
    func roll(_ seconds: Double, _ pose: (Double) -> CameraPose?) throws {
      for i in 0..<Int(seconds * 60) {
        if !g.paused {
          g.conduct(dt)
          #if CROWD
          g.perform(CACurrentMediaTime())
          if let crowd = g.crowd { for e in crowd.events { heard[e.what, default: 0] += 1 } }
          #endif
        }
        if let r = rain { g.field.sky.state.rain = r }
        if let p = pose(Double(i) * dt) { g.field.pose = p; g.field.aim() }
        let t = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        if room {
          let eye = g.field.eye
          g.sound.update(stage: g.field.stage ?? g.after, eye: eye.simdWorldPosition, forward: eye.simdWorldFront, lookDistance: g.field.distance,
            rain: g.field.sky.state.rain, wind: g.field.sky.state.wind, paused: false, room: true)
        } else { g.listen() }
        spent.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t) / 1000)
        try tape.roll()
      }
    }
    func scene(_ name: String, _ seconds: Double, _ pose: @escaping (Double) -> CameraPose?) throws {
      try roll(2.5, { _ in pose(0) })
      try tape.open(name)
      try roll(seconds, pose)
      tape.close()
      let e = g.field.eye.simdWorldPosition
      say(String(format: "scene %@ %.0f s, clock %.0f, eye (%.0f %.0f %.0f), distance %.0f, rain %.2f", name, seconds, g.elapsed, e.x, e.y, e.z, g.field.distance, g.field.sky.state.rain))
    }
    func hot() -> Stage.Figure {
      let s = g.field.stage ?? g.after
      let all = s.figures.filter { $0.shown && $0.fighting }
      return all.max { a, b in
        func near(_ f: Stage.Figure) -> Int { all.filter { hypot($0.x - f.x, $0.z - f.z) < 15 }.count }
        return near(a) < near(b)
      } ?? s.figures.first(where: \.shown)!
    }
    func at(_ f: Stage.Figure, _ distance: Double, _ angle: Double = 0.6, _ pitch: Double = 0.15) -> CameraPose {
      CameraPose(x: f.x, z: f.z, rise: f.y + 1.5, angle: angle, pitch: pitch, distance: distance)
    }
    let first = hot()
    var f: Stage.Figure { (g.field.stage ?? g.after).figures[first.id] }
    say("loudest place company \(f.id) at (\(Int(f.x)), \(Int(f.z))), fighting:", g.after.figures.filter { $0.shown && $0.fighting }.count)
    let long = Stand.number("long", 0), short = Stand.flag("short") != nil
    if long > 0 {
      rain = nil
      try scene("night", long) { t in at(hot(), 45 + 25 * sin(t * 0.05), t * 0.02, 0.4) }
    } else {
      try scene("close", 12) { _ in at(f, 4) }
      try scene("crowd", 12) { _ in at(f, 14) }
      try scene("middle", 12) { _ in at(f, 60, 0.6, 0.4) }
      try scene("high", 12) { _ in at(f, 190, 0.6, 1.2) }
    }
    if long == 0, !short {
      for (i, a) in [0, 1.5708, 3.1416, 4.7124].enumerated() {
        try scene("turn\(i * 90)", 8) { _ in
          let r = 22.0, x = f.x + r, z = f.z
          return CameraPose(x: x - sin(a) * 4, z: z - cos(a) * 4, rise: f.y + 1.5, angle: a, pitch: 0, distance: 4)
        }
      }
      try scene("zoom", 16) { t in
        let u = min(1, max(0, (abs(t - 8) - 1.5) / 5)), far = 1 - u * u * (3 - 2 * u)
        return at(f, 4 + 186 * far, 0.6, 0.15 + 1.0 * far)
      }
      rain = 0.95
      try scene("rain-close", 12) { _ in at(f, 4) }
      try scene("rain-high", 12) { _ in at(f, 190, 0.6, 1.2) }
      room = true
      try scene("indoors", 12) { _ in CameraPose(x: 0, z: -70, rise: 12, angle: 0, pitch: 0, distance: 4) }
      room = false
      rain = 0
      g.paused = true
      try scene("paused", 8) { _ in at(f, 4) }
      g.paused = false
      g.menu = true
      try scene("menu", 12) { _ in CameraPose(x: 0, z: 0, rise: 2, angle: 0.36, pitch: 0.25, distance: 100) }
      g.menu = false
    }
    say(String(format: "listen() on the main thread, us: p50 %.0f p95 %.0f worst %.0f", pct(spent, 0.5), pct(spent, 0.95), spent.max() ?? 0))
    say("blows, steps and falls the soldiers reported:", heard.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" })
    let cpu = g.sound.updateCPU()
    say(String(format: "mix worker, us: p50 %.0f p95 %.0f worst %.0f", pct(cpu, 0.5), pct(cpu, 0.95), cpu.max() ?? 0))
  }
}
