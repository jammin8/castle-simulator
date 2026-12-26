import Cocoa
import SceneKit
@testable import vesper

func say(_ parts: Any...) {
  print(parts.map { "\($0)" }.joined(separator: " "))
  fflush(stdout)
}

func pct(_ v: [Double], _ q: Double) -> Double {
  guard !v.isEmpty else { return 0 }
  let s = v.sorted()
  return s[min(s.count - 1, Int(Double(s.count) * q))]
}

final class Watch: NSObject, SCNSceneRendererDelegate {
  static var limit = 0.025
  struct Stall { var at: Double; var length: Double; var note: String; var frames: [UInt] }

  private let lock = NSLock()
  private var busySince = 0.0
  private var held: [UInt] = []
  private var heldLength = 0.0
  private(set) var stalls: [Stall] = []
  private(set) var busy: [Double] = []
  private var shown: [Double] = []
  private var eyes: [SIMD3<Float>] = []
  private var main: thread_t = 0
  private var observers: [CFRunLoopObserver] = []
  private var alive = true
  struct Stop { var when: Double; var at: Double; var length: Double; var note: String; var main: [UInt]; var draw: [UInt]; var looks: [[UInt]] }
  static var stop = 0.0
  private var stops: [Stop] = []
  private var told = 0
  private var drawing: thread_t = 0
  private var lastShown = 0.0
  private var mainHeld: [UInt] = []
  private var looks: [[UInt]] = []
  private var looked = 0.0
  private var drawHeld: [UInt] = []
  private var thawed = 0.0
  private var thaws: [Double] = []
  private var thaw: DispatchSourceSignal?
  private let began = CACurrentMediaTime()
  var note = "launch"
  weak var game: Game?

  func begin() {
    main = pthread_mach_thread_np(pthread_self())
    let wake = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, -1_000_000) { [weak self] _, _ in
      self?.open()
    }!
    let rest = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 1_000_000) { [weak self] _, _ in
      self?.close()
    }!
    let pass = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeTimers.rawValue, true, -1_000_000) { [weak self] _, _ in
      self?.close()
      self?.open()
    }!
    observers = [wake, pass, rest]
    for o in observers { CFRunLoopAddObserver(CFRunLoopGetMain(), o, .commonModes) }
    let t = Thread { [weak self] in
      while let self, self.alive {
        usleep(4000)
        self.look()
        self.pulse()
      }
    }
    t.qualityOfService = .userInteractive
    t.start()
  }

  func end() { alive = false; if let heart { try? "over".write(toFile: heart, atomically: false, encoding: .utf8) } }

  private let heart = ProcessInfo.processInfo.environment["QA_HEART"]
  private var pulsed = 0.0
  private func pulse() {
    guard let heart, Watch.stop > 0 else { return }
    let now = CACurrentMediaTime()
    guard now - pulsed > 0.2 else { return }
    pulsed = now
    let (still, name) = lock.withLock { (lastShown > 0 ? now - lastShown : now - max(began + 20, thawed + 1), note) }
    try? String(format: "%.2f %@", max(0, still), name).write(toFile: heart, atomically: false, encoding: .utf8)
  }

  func freezable() {
    signal(SIGCONT, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: SIGCONT, queue: .global(qos: .userInteractive))
    source.setEventHandler { [weak self] in self?.lock.withLock { self?.thawed = CACurrentMediaTime(); self?.thaws.append(CACurrentMediaTime()); self?.busySince = 0; self?.lastShown = 0 } }
    source.resume()
    thaw = source
  }

  func newStops() -> [Stop] {
    lock.withLock {
      let ripe = CACurrentMediaTime() - 1
      var out: [Stop] = []
      while told < stops.count, stops[told].when + stops[told].length < ripe {
        let s = stops[told]
        told += 1
        if !thaws.contains(where: { $0 > s.when - 0.3 && $0 < s.when + s.length + 0.3 }) { out.append(s) }
      }
      return out
    }
  }

  func sinceThaw(_ when: Double) -> Double? { lock.withLock { thaws.last { $0 <= when }.map { when - $0 } } }

  static var byScreen = false
  private(set) var calls = [String: Int]()
  weak var after: SCNSceneRendererDelegate?
  func follow(_ pace: Any) {
    guard let c = Mirror(reflecting: pace).children.first(where: { $0.label == "next" }) else { return }
    if let d = c.value as? SCNSceneRendererDelegate, d !== self { after = d }
  }
  private func tell(_ name: String) { lock.withLock { calls[name, default: 0] += 1 } }
  func renderer(_ renderer: SCNSceneRenderer, didApplyAnimationsAtTime time: TimeInterval) { tell("didApplyAnimations"); after?.renderer?(renderer, didApplyAnimationsAtTime: time) }
  func renderer(_ renderer: SCNSceneRenderer, didApplyConstraintsAtTime time: TimeInterval) { tell("didApplyConstraints"); after?.renderer?(renderer, didApplyConstraintsAtTime: time) }
  func renderer(_ renderer: SCNSceneRenderer, didSimulatePhysicsAtTime time: TimeInterval) { tell("didSimulatePhysics"); after?.renderer?(renderer, didSimulatePhysicsAtTime: time) }
  func renderer(_ renderer: SCNSceneRenderer, willRenderScene scene: SCNScene, atTime time: TimeInterval) { tell("willRenderScene"); after?.renderer?(renderer, willRenderScene: scene, atTime: time) }
  func onScreen() { if Watch.byScreen { count(.zero) } }

  func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
    tell("updateAtTime")
    after?.renderer?(renderer, updateAtTime: time)
    guard Watch.stop > 0 else { return }
    let me = pthread_mach_thread_np(pthread_self())
    lock.withLock { drawing = me }
  }

  private func open() { lock.withLock { busySince = CACurrentMediaTime(); held = []; heldLength = 0 } }

  private func close() {
    lock.withLock {
      guard busySince > 0 else { return }
      let now = CACurrentMediaTime(), length = now - busySince
      busy.append(length)
      if length > Watch.limit { stalls.append(Stall(at: busySince - began, length: length, note: note, frames: held)) }
      busySince = 0
    }
  }

  private func look() {
    lock.lock()
    defer { lock.unlock() }
    if Watch.stop > 0, lastShown > 0, mainHeld.isEmpty, CACurrentMediaTime() - lastShown > Watch.stop * 0.7 {
      var raw = [UInt](repeating: 0, count: 60)
      let deep = stackOf(main, &raw, 60)
      mainHeld = deep > 0 ? Array(raw.prefix(deep)) : [0]
      if drawing != 0 {
        let far = stackOf(drawing, &raw, 60)
        drawHeld = Array(raw.prefix(far))
      }
    }
    if Watch.stop > 0, !mainHeld.isEmpty, looks.count < 200, CACurrentMediaTime() - looked > 0.04 {
      var raw = [UInt](repeating: 0, count: 60)
      let deep = stackOf(main, &raw, 60)
      if deep > 0 { looks.append(Array(raw.prefix(deep))) }
      looked = CACurrentMediaTime()
    }
    guard busySince > 0 else { return }
    let length = CACurrentMediaTime() - busySince
    guard length > Watch.limit * 0.6, held.isEmpty else { return }
    var raw = [UInt](repeating: 0, count: 60)
    let n = Int(stackOf(main, &raw, 60))
    held = Array(raw.prefix(n))
  }

  func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
    tell("didRenderScene")
    after?.renderer?(renderer, didRenderScene: scene, atTime: time)
    if !Watch.byScreen { count(renderer.pointOfView?.presentation.simdWorldPosition ?? .zero) }
  }

  private func count(_ eye: SIMD3<Float>) {
    let now = CACurrentMediaTime()
    lock.withLock {
      if Watch.stop > 0 {
        if lastShown > 0, now - lastShown > Watch.stop, now - thawed > 1 {
          stops.append(Stop(when: lastShown, at: lastShown - began, length: now - lastShown, note: note, main: mainHeld, draw: drawHeld, looks: looks))
        }
        lastShown = now
        drawing = 0
        if !mainHeld.isEmpty { mainHeld = []; drawHeld = []; looks = [] }
      }
      shown.append(now)
      eyes.append(eye)
    }
  }

  struct Pace { var frames = 0; var seconds = 0.0; var p50 = 0.0; var p95 = 0.0; var worst = 0.0; var late = 0
    var fps: Double { seconds > 0 ? Double(frames) / seconds : 0 }
  }

  func mark() -> Int { lock.withLock { shown.count } }

  func pace(since: Int) -> Pace {
    lock.withLock {
      let v = Array(shown[min(since, shown.count)...])
      guard v.count > 2 else { return Pace() }
      let gaps = zip(v.dropFirst(), v).filter { !($1 < thawed && thawed <= $0) }.map { ($0 - $1) * 1000 }
      return Pace(frames: gaps.count, seconds: gaps.reduce(0, +) / 1000, p50: pct(gaps, 0.5), p95: pct(gaps, 0.95), worst: gaps.max()!, late: gaps.filter { $0 > 25 }.count)
    }
  }

  func trail(since: Int) -> [(Double, SIMD3<Float>)] {
    lock.withLock { Array(zip(shown[since...], eyes[since...])) }
  }

  func busyMark() -> Int { lock.withLock { busy.count } }
  func busyPace(since: Int) -> (p50: Double, p95: Double, worst: Double) {
    lock.withLock {
      let v = busy[since...].map { $0 * 1000 }
      return (pct(v, 0.5), pct(v, 0.95), v.max() ?? 0)
    }
  }

  static func name(_ address: UInt) -> String {
    var info = Dl_info()
    guard dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0, let s = info.dli_sname else { return String(address, radix: 16) }
    return demangle(String(cString: s))
  }

  static func demangle(_ s: String) -> String {
    typealias F = @convention(c) (UnsafePointer<CChar>?, UInt, UnsafeMutablePointer<CChar>?, UnsafeMutablePointer<UInt>?, UInt32) -> UnsafeMutablePointer<CChar>?
    guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "swift_demangle") else { return s }
    let f = unsafeBitCast(p, to: F.self)
    guard let r = f(s, UInt(s.utf8.count), nil, nil, 0) else { return s }
    defer { free(r) }
    return String(cString: r)
  }

  static func summed(_ looks: [[UInt]]) -> String {
    var known: [UInt: String] = [:], freed = 0, grass = 0, idle = 0, kinds: [String: Int] = [:]
    for frames in looks {
      var names: [String] = []
      for f in frames {
        if known[f] == nil { known[f] = name(f) }
        names.append(known[f]!)
      }
      let own = names.filter { $0.contains("vesper.") && !$0.contains("vesper.Lab") && !$0.contains("vesper.Watch") }
      let turf = names.contains { $0.contains("TurfChunk") || $0.contains("TurfBuild") }
      if turf, names.contains(where: { $0.contains("dealloc") || $0.contains("deinit") || $0.contains("release") }) { freed += 1 }
      if turf || names.contains(where: { $0.contains("vesper.Understory") }) { grass += 1 }
      if own.isEmpty, names.first?.contains("mach_msg") == true { idle += 1 }
      let key = own.isEmpty ? names.prefix(3).joined(separator: " < ") : (names.prefix(1) + own.prefix(2)).joined(separator: " < ")
      kinds[String(key.prefix(230)), default: 0] += 1
    }
    let top = kinds.sorted { $0.value > $1.value }.prefix(4).map { "    \($0.value) x \($0.key)" }.joined(separator: "\n")
    return "  looks at main \(looks.count): waiting \(idle), in the grass code \(grass), freeing grass \(freed)\n" + top
  }

  static func told(_ frames: [UInt]) -> String {
    let names = frames.map(name), own = names.filter { $0.contains("vesper.") }.prefix(3)
    return (own.isEmpty ? names.prefix(6) : (names.prefix(2) + own)[...]).joined(separator: " < ")
  }

  func report() {
    let all = lock.withLock { stalls }
    say("STALLS over \(Int(Watch.limit * 1000)) ms:", all.count)
    var kinds: [String: (Int, Double)] = [:]
    for s in all {
      let names = s.frames.map(Watch.name)
      let own = names.filter { $0.contains("vesper.") || $0.contains("Game") || $0.contains("Field") }.prefix(3)
      let top = own.isEmpty ? names.prefix(4).joined(separator: " < ") : own.joined(separator: " < ")
      say(String(format: "stall %7.2f s  %7.1f ms  [%@]  %@", s.at, s.length * 1000, s.note, String(top.prefix(260))))
      let k = s.note
      let old = kinds[k] ?? (0, 0)
      kinds[k] = (old.0 + 1, max(old.1, s.length * 1000))
    }
    for (k, v) in kinds.sorted(by: { $0.value.1 > $1.value.1 }) { say(String(format: "stall group [%@] %d times, worst %.0f ms", k, v.0, v.1)) }
  }
}

func megabytes() -> Double { Double(footprintBytes()) / 1_048_576 }

struct Verdicts {
  static var bad = 0
  static func check(_ ok: Bool, _ name: String, _ detail: String = "") {
    if !ok { bad += 1 }
    say(ok ? "ok  " : "FAIL", name, detail.isEmpty ? "" : "| " + detail)
  }
}
