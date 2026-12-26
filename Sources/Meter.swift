import Cocoa
import Darwin
import SceneKit
import os

final class Meter: NSObject, SCNSceneRendererDelegate {
  static let shared = Meter()
  static let on = CommandLine.arguments.contains { $0.hasPrefix("--meter") }
  static let model = CommandLine.arguments.contains("--model")
  private static let signs = OSSignposter(subsystem: "vesper", category: .pointsOfInterest)
  private static let born: Double = {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &info, size) == size else { return Date().timeIntervalSince1970 }
    return Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1e6
  }()

  struct Series {
    var wall = [Float]()
    var cpu = [Float]()
    mutating func add(_ w: UInt64, _ c: UInt64) {
      wall.append(Float(w) / 1e6)
      cpu.append(Float(c) / 1e6)
    }
  }

  private var spans = [String: Series]()
  private var busy = Series()
  private var pictures = Series()
  private var encode = Series()
  private var gaps = [Float]()
  private var marks = [(String, Double, Double, Double)]()
  private var lines = [String]()
  private let lock = NSLock()
  private var recording = false
  private var wokeWall: UInt64 = 0, wokeCPU: UInt64 = 0
  private var sinceWall: UInt64 = 0, sinceCPU: UInt64 = 0
  private var encodeWall: UInt64 = 0, encodeCPU: UInt64 = 0
  private var lastPicture: UInt64 = 0
  private var drawn = 0
  private var beganWall: UInt64 = 0
  var drew: (() -> Void)?
  private var trail = [SIMD3<Float>]()

  @inline(__always) static func wall() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
  @inline(__always) static func cpu() -> UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }

  @inline(__always) static func span<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
    guard on else { return try body() }
    let state = signs.beginInterval(name)
    let w = wall(), c = cpu()
    defer {
      shared.note("\(name)", wall() - w, cpu() - c)
      signs.endInterval(name, state)
    }
    return try body()
  }

  static func timed<T>(_ name: String, _ body: () throws -> T) rethrows -> T {
    guard on else { return try body() }
    let w = wall(), c = cpu()
    defer { shared.note(name, wall() - w, cpu() - c) }
    return try body()
  }

  private func note(_ name: String, _ w: UInt64, _ c: UInt64) {
    lock.withLock { if recording { spans[name, default: Series()].add(w, c) } }
  }

  static func mark(_ name: String) {
    guard on else { return }
    let at = Date().timeIntervalSince1970 - born
    shared.lock.withLock { shared.marks.append((name, at, footprint(), spent())) }
  }

  static func footprint() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let ok = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return ok == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
  }

  static func spent() -> Double {
    var use = rusage()
    getrusage(RUSAGE_SELF, &use)
    return Double(use.ru_utime.tv_sec + use.ru_stime.tv_sec) * 1000 + Double(use.ru_utime.tv_usec + use.ru_stime.tv_usec) / 1000
  }

  static func faults() -> (minor: Int, major: Int) {
    var use = rusage()
    getrusage(RUSAGE_SELF, &use)
    return (use.ru_minflt, use.ru_majflt)
  }

  func watch() {
    guard Meter.on else { return }
    let wake = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, -10_000_000) { [unowned self] _, _ in
      wokeWall = Meter.wall()
      wokeCPU = Meter.cpu()
    }
    let rest = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 10_000_000) { [unowned self] _, _ in
      guard wokeWall > 0 else { return }
      let w = Meter.wall() - wokeWall, c = Meter.cpu() - wokeCPU
      wokeWall = 0
      lock.withLock {
        sinceWall += w
        sinceCPU += c
        if recording { busy.add(w, c) }
      }
    }
    CFRunLoopAddObserver(CFRunLoopGetMain(), wake, .commonModes)
    CFRunLoopAddObserver(CFRunLoopGetMain(), rest, .commonModes)
  }

  func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
    encodeWall = Meter.wall()
    encodeCPU = Meter.cpu()
  }

  func renderer(_ renderer: SCNSceneRenderer, willRenderScene scene: SCNScene, atTime time: TimeInterval) {
    guard recording, let eye = renderer.pointOfView?.presentation.simdWorldPosition else { return }
    lock.withLock { trail.append(eye) }
  }

  func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
    let now = Meter.wall(), used = Meter.cpu()
    lock.withLock {
      drawn += 1
      if recording {
        encode.add(now - encodeWall, used - encodeCPU)
        pictures.add(sinceWall, sinceCPU)
        if lastPicture > 0 { gaps.append(Float(now - lastPicture) / 1e6) }
      }
      sinceWall = 0
      sinceCPU = 0
      lastPicture = now
    }
    drew?()
  }

  func begin() {
    lock.withLock {
      spans = [:]
      busy = Series()
      pictures = Series()
      encode = Series()
      gaps = []
      trail = []
      lastPicture = 0
      sinceWall = 0
      sinceCPU = 0
      recording = true
      beganWall = Meter.wall()
    }
  }

  private static func shape(_ v: [Float]) -> (mean: Double, p50: Double, p95: Double, p99: Double, top: Double, sum: Double) {
    guard !v.isEmpty else { return (0, 0, 0, 0, 0, 0) }
    let s = v.sorted(), sum = v.reduce(0.0) { $0 + Double($1) }
    func at(_ q: Double) -> Double { Double(s[min(s.count - 1, Int(q * Double(s.count)))]) }
    return (sum / Double(s.count), at(0.5), at(0.95), at(0.99), Double(s.last!), sum)
  }

  func tell(_ s: String) {
    lines.append(s)
    print(s)
    fflush(stdout)
  }

  func report(_ title: String, view: SCNView? = nil) {
    let (spans, busy, pictures, encode, gaps, trail, took) = lock.withLock {
      recording = false
      return (self.spans, self.busy, self.pictures, self.encode, self.gaps, self.trail, Double(Meter.wall() - beganWall) / 1e9)
    }
    let n = max(1, pictures.wall.count)
    func row(_ name: String, _ s: Series, each: Bool = true) {
      let c = Meter.shape(s.cpu), w = Meter.shape(s.wall)
      let line = String(
        format: "%@ n=%d cpu/picture %.3f | cpu mean %.3f p50 %.3f p95 %.3f p99 %.3f max %.2f | wall mean %.3f p95 %.3f max %.2f",
        name.padding(toLength: 16, withPad: " ", startingAt: 0), s.cpu.count, c.sum / Double(n), c.mean, c.p50, c.p95, c.p99, c.top, w.mean, w.p95, w.top)
      tell(line)
    }
    tell("== \(title): \(n) pictures in \(String(format: "%.2f", took)) s = \(String(format: "%.1f", Double(n) / took)) a second")
    let g = Meter.shape(gaps)
    tell(String(format: "gap ms mean %.2f p50 %.2f p95 %.2f p99 %.2f max %.1f over25 %d over33 %d", g.mean, g.p50, g.p95, g.p99, g.top, gaps.filter { $0 > 25 }.count, gaps.filter { $0 > 33.4 }.count))
    let steps = zip(trail.dropFirst(), trail).map { simd_distance($0, $1) }
    let moved = steps.filter { $0 > 0.0005 }.sorted()
    if !moved.isEmpty {
      let usual = moved[moved.count / 2]
      let still = steps.filter { $0 < usual * 0.25 }.count, double = steps.filter { $0 > usual * 1.7 }.count
      let share = 100 / Double(steps.count)
      tell(String(format: "camera: usual step %.3f m, repeated pictures %.0f%%, double steps %.0f%%", usual, Double(still) * share, Double(double) * share))
    }
    row("MAIN/picture", pictures)
    row("main bursts", busy)
    row("scene thread", encode)
    for (name, s) in spans.sorted(by: { Meter.shape($0.value.cpu).sum > Meter.shape($1.value.cpu).sum }) { row(name, s) }
    tell("bursts over 25 ms: wall \(busy.wall.filter { $0 > 25 }.count) cpu \(busy.cpu.filter { $0 > 25 }.count)")
    let f = Meter.faults()
    tell(String(format: "footprint MB %.0f faults minor %d major %d thermal %d", Meter.footprint(), f.minor, f.major, ProcessInfo.processInfo.thermalState.rawValue))
    if let view { census(view) }
  }

  func census(_ view: SCNView) {
    guard let scene = view.scene else { return }
    var nodes = 0, shown = 0, drawn = 0, geometries = Set<ObjectIdentifier>(), materials = Set<ObjectIdentifier>(), particles = 0, lights = 0
    var perRoot = [String: (Int, Int)]()
    func walk(_ n: SCNNode, _ visible: Bool, _ root: String) {
      nodes += 1
      let v = visible && !n.isHidden && n.opacity > 0
      if v { shown += 1 }
      perRoot[root, default: (0, 0)].0 += 1
      if let g = n.geometry {
        geometries.insert(ObjectIdentifier(g))
        g.materials.forEach { materials.insert(ObjectIdentifier($0)) }
        if v {
          drawn += g.elements.count
          perRoot[root, default: (0, 0)].1 += g.elements.count
        }
      }
      particles += n.particleSystems?.count ?? 0
      if n.light != nil { lights += 1 }
      n.childNodes.forEach { walk($0, v, root) }
    }
    for c in scene.rootNode.childNodes { walk(c, !scene.rootNode.isHidden, c.name ?? "unnamed") }
    tell("nodes \(nodes) shown \(shown) elements shown \(drawn) geometries \(geometries.count) materials \(materials.count) particle systems \(particles) lights \(lights)")
    for (name, c) in perRoot.sorted(by: { $0.value.0 > $1.value.0 }).prefix(12) { tell("  \(name): nodes \(c.0) elements \(c.1)") }
  }

  func launch() {
    var before = 0.0, work = 0.0
    for (name, at, mb, used) in lock.withLock({ marks }) {
      tell(String(format: "launch %@ at %.0f ms (+%.0f) cpu +%.0f ms footprint %.0f MB", name.padding(toLength: 18, withPad: " ", startingAt: 0), at * 1000, (at - before) * 1000, used - work, mb))
      before = at
      work = used
    }
  }
}
