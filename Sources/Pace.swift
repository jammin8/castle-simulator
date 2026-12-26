import QuartzCore
import SceneKit

final class Pace: NSObject, SCNSceneRendererDelegate {
  private let turn: (Double) -> Void
  private let gate = NSLock()
  private weak var view: SCNView?
  private weak var next: SCNSceneRendererDelegate?
  private var queued = false
  private var drawn = 0
  private var unheard = 0
  private var stamp = 0.0
  private var last = 0.0
  private var heard = 0
  private var silence = 0.0
  private var inside = false
  private var timer: Timer?
  private(set) var turns = 0

  init(_ turn: @escaping (Double) -> Void) { self.turn = turn }

  func start(_ view: SCNView) {
    timer?.invalidate()
    self.view = view
    if view.delegate !== self { next = view.delegate }
    view.delegate = self
    let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
      guard let self else { return }
      self.heal()
      if CACurrentMediaTime() - self.last > 0.05 { self.run(CACurrentMediaTime()) }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    if let view, view.delegate === self { view.delegate = next }
  }

  private func heal() {
    let count = read(), now = CACurrentMediaTime()
    if count != heard || silence == 0 {
      heard = count
      silence = now
    }
    guard now - silence > 0.25, let view, view.delegate !== self else { return }
    next = view.delegate
    view.delegate = self
    silence = now
  }

  func read() -> Int { gate.withLock { drawn } }

  private func run(_ time: Double) {
    last = CACurrentMediaTime()
    turns += 1
    turn(time)
  }

  private func call() {
    let free = gate.withLock {
      drawn += 1
      defer { queued = true }
      return !queued
    }
    guard free else { return }
    CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) { [weak self] in
      guard let self else { return }
      let time = self.gate.withLock {
        self.queued = false
        return self.stamp
      }
      self.run(time)
    }
    CFRunLoopWakeUp(CFRunLoopGetMain())
  }

  @discardableResult
  private func pass(_ renderer: SCNSceneRenderer, _ job: (SCNSceneRendererDelegate) -> Void) -> Bool {
    guard !inside else { return false }
    inside = true
    defer { inside = false }
    if let next, renderer.delegate !== next { job(next) }
    return true
  }

  func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
    gate.withLock {
      stamp = time
      unheard += 1
    }
    pass(renderer) { $0.renderer?(renderer, updateAtTime: time) }
  }

  func renderer(_ renderer: SCNSceneRenderer, didApplyAnimationsAtTime time: TimeInterval) {
    pass(renderer) { $0.renderer?(renderer, didApplyAnimationsAtTime: time) }
  }

  func renderer(_ renderer: SCNSceneRenderer, didSimulatePhysicsAtTime time: TimeInterval) {
    pass(renderer) { $0.renderer?(renderer, didSimulatePhysicsAtTime: time) }
  }

  func renderer(_ renderer: SCNSceneRenderer, didApplyConstraintsAtTime time: TimeInterval) {
    guard pass(renderer, { $0.renderer?(renderer, didApplyConstraintsAtTime: time) }) else { return }
    if gate.withLock({ unheard > 2 }) { call() }
  }

  func renderer(_ renderer: SCNSceneRenderer, willRenderScene scene: SCNScene, atTime time: TimeInterval) {
    pass(renderer) { $0.renderer?(renderer, willRenderScene: scene, atTime: time) }
  }

  func renderer(_ renderer: SCNSceneRenderer, didRenderScene scene: SCNScene, atTime time: TimeInterval) {
    guard pass(renderer, { $0.renderer?(renderer, didRenderScene: scene, atTime: time) }) else { return }
    gate.withLock { unheard = 0 }
    call()
  }
}
