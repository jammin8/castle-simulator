import AppKit
import Metal
import QuartzCore
import SceneKit

class StageView: SCNView {
  static let own = !CommandLine.arguments.contains("--scnview") && (CommandLine.arguments.contains("--presenter") || StageView.standard)
  static let standard = false
  static let draws = CommandLine.arguments.first { $0.hasPrefix("--scale=") }.flatMap { Double($0.dropFirst(8)) } ?? 1
  static let edges: SCNAntialiasingMode = CommandLine.arguments.contains("--edges=1") ? .none : CommandLine.arguments.contains("--edges=2") ? .multisampling2X : .multisampling4X

  private(set) var presenter: Presenter?

  private func raise() -> Presenter? {
    guard StageView.own else { return nil }
    if let presenter { return presenter }
    let made = Presenter(frame: bounds, options: nil)
    made.autoresizingMask = [.width, .height]
    made.antialiasingMode = StageView.edges
    made.internalScale = StageView.draws
    made.tone = .passthrough
    made.allowsExtendedRange = false
    made.timed = { Governor.recordGpuTime($0) }
    presenter = made
    addSubview(made, positioned: .below, relativeTo: nil)
    return made
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let found = super.hitTest(point)
    return found != nil && found === presenter ? self : found
  }

  override var scene: SCNScene? {
    get { StageView.own ? presenter?.scene : super.scene }
    set { if let own = raise() { own.scene = newValue } else { super.scene = newValue } }
  }

  override var pointOfView: SCNNode? {
    get { StageView.own ? presenter?.pointOfView : super.pointOfView }
    set { if let own = raise() { own.pointOfView = newValue } else { super.pointOfView = newValue } }
  }

  override var delegate: SCNSceneRendererDelegate? {
    get { StageView.own ? presenter?.delegate : super.delegate }
    set { if let own = raise() { own.delegate = newValue } else { super.delegate = newValue } }
  }

  override var isPlaying: Bool {
    get { super.isPlaying }
    set { if let own = raise() { own.isPlaying = newValue } else { super.isPlaying = newValue } }
  }

  override var antialiasingMode: SCNAntialiasingMode {
    get { StageView.own ? StageView.edges : super.antialiasingMode }
    set { if !StageView.own { super.antialiasingMode = newValue } }
  }

  override var preferredFramesPerSecond: Int {
    get { StageView.own ? presenter?.preferredFramesPerSecond ?? 60 : super.preferredFramesPerSecond }
    set { if let own = raise() { own.preferredFramesPerSecond = newValue } else { super.preferredFramesPerSecond = newValue } }
  }

  override var autoenablesDefaultLighting: Bool {
    get { StageView.own ? presenter?.autoenablesDefaultLighting ?? false : super.autoenablesDefaultLighting }
    set { if let own = raise() { own.autoenablesDefaultLighting = newValue } else { super.autoenablesDefaultLighting = newValue } }
  }

  override var commandQueue: MTLCommandQueue? { raise()?.commandQueue ?? super.commandQueue }

  override func snapshot() -> NSImage { raise()?.snapshot() ?? super.snapshot() }

  override func prepare(_ object: Any, shouldAbortBlock block: (() -> Bool)? = nil) -> Bool {
    raise()?.renderer.prepare(object, shouldAbortBlock: block) ?? super.prepare(object, shouldAbortBlock: block)
  }

  override func prepare(_ objects: [Any], completionHandler: ((Bool) -> Void)? = nil) {
    if let own = raise() { own.renderer.prepare(objects, completionHandler: completionHandler) } else { super.prepare(objects, completionHandler: completionHandler) }
  }
}
