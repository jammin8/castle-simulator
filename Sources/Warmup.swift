import AppKit
import Metal
import QuartzCore
import SceneKit

enum Warmup {
  static var park = SCNVector3(0, -60_000, 0)
  private(set) static var made = 0
  private static let gate = NSLock()
  private typealias Late = (shape: SCNGeometry, materials: [SCNMaterial], shadow: Bool, opacity: CGFloat, skinner: SCNSkinner?)
  private static var later = [Late](), kept = [SCNGeometry]()
  private static weak var view: SCNView?
  private static weak var scene: SCNScene?
  private static var busy = false
  private(set) static var batches = 0

  static func also(_ geometry: SCNGeometry, _ materials: [SCNMaterial], shadow: Bool = false, opacity: CGFloat = 1, skinner: SCNSkinner? = nil) {
    gate.withLock { later.append((geometry, materials, shadow, opacity, skinner)) }
    DispatchQueue.main.async { follow() }
  }

  private static func lateOnes() -> [SCNNode] {
    let list = gate.withLock {
      defer { later.removeAll() }
      return later
    }
    return list.map { one in
      one.materials.forEach { FlameField.shared.adopt($0) }
      let copy = SCNNode(geometry: filled(one.shape, one.materials))
      kept.append(copy.geometry!)
      copy.skinner = jointed(one.skinner, copy.geometry!)
      copy.castsShadow = one.shadow
      copy.opacity = one.opacity
      return copy
    }
  }

  private static func follow() {
    guard !busy, let view, let scene else { return }
    let list = lateOnes()
    guard !list.isEmpty else { return }
    let holder = SCNNode()
    holder.name = "warmup"
    holder.position = park
    list.forEach(holder.addChildNode)
    batches += 1
    busy = true
    build(view, scene, holder) {
      busy = false
      follow()
    }
  }

  private static func build(_ view: SCNView, _ scene: SCNScene, _ holder: SCNNode, then: @escaping () -> Void) {
    scene.rootNode.addChildNode(holder)
    view.prepare([scene]) { _ in
      DispatchQueue.main.async {
        holder.removeFromParentNode()
        then()
      }
    }
  }

  private static let blank: SCNMaterialProperty? = {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
    return MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: d).map { SCNMaterialProperty(contents: $0) }
  }()
  private(set) static var bare = Set<String>()

  private static func unset(_ code: [SCNShaderModifierEntryPoint: String]?, _ owner: NSObject) -> Set<String> {
    asked(code, only: "texture").filter { owner.value(forKey: $0) == nil }
  }

  private static func whole(_ m: SCNMaterial) -> SCNMaterial {
    let empty = unset(m.shaderModifiers, m)
    guard !empty.isEmpty, let blank else { return m }
    bare.formUnion(empty)
    let copy = m.copy() as! SCNMaterial
    for name in asked(m.shaderModifiers) { if let value = m.value(forKey: name) ?? (empty.contains(name) ? blank : nil) { copy.setValue(value, forKey: name) } }
    return copy
  }

  private static func wanting(_ g: SCNGeometry) -> Bool {
    !unset(g.shaderModifiers, g).isEmpty || g.materials.contains { !unset($0.shaderModifiers, $0).isEmpty }
  }

  private static func asked(_ code: [SCNShaderModifierEntryPoint: String]?, only kind: String = "") -> Set<String> {
    var names = Set<String>()
    for text in (code ?? [:]).values {
      guard let from = text.range(of: "#pragma arguments")?.upperBound else { continue }
      let rest = text[from...], part = rest[..<(rest.range(of: "#pragma")?.lowerBound ?? rest.endIndex)]
      for line in part.split(whereSeparator: { $0 == ";" || $0 == "\n" }) {
        guard kind.isEmpty || line.contains(kind), let word = line.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "_") }).last, let first = word.first, !first.isNumber else { continue }
        names.insert(String(word))
      }
    }
    return names
  }

  private static func empty(_ e: SCNGeometryElement) -> Bool { e.primitiveRange.location != NSNotFound && e.primitiveRange.length == 0 }

  private static func filled(_ g: SCNGeometry, _ materials: [SCNMaterial]? = nil) -> SCNGeometry {
    let short = wanting(g)
    guard materials != nil || short || g.elements.contains(where: empty) else { return g }
    let mesh = SCNGeometry(
      sources: g.sources,
      elements: g.elements.map { e in
        let corners = e.primitiveType == .point ? 1 : e.primitiveType == .line ? 2 : 3
        return SCNGeometryElement(indices: [Int32](repeating: 0, count: corners), primitiveType: e.primitiveType == .polygon ? .triangles : e.primitiveType)
      })
    mesh.materials = (materials ?? g.materials).map(whole)
    mesh.program = g.program
    mesh.shaderModifiers = g.shaderModifiers
    let empty = unset(g.shaderModifiers, g)
    for name in asked(g.shaderModifiers) { if let value = g.value(forKey: name) ?? (empty.contains(name) ? blank : nil) { mesh.setValue(value, forKey: name) } }
    mesh.boundingBox = (min: SCNVector3(-1, -1, -1), max: SCNVector3(1, 1, 1))
    return mesh
  }

  private static func jointed(_ s: SCNSkinner?, _ g: SCNGeometry) -> SCNSkinner? {
    guard let s else { return nil }
    let made = SCNSkinner(baseGeometry: g, bones: s.bones, boneInverseBindTransforms: s.boneInverseBindTransforms, boneWeights: s.boneWeights, boneIndices: s.boneIndices)
    made.skeleton = s.skeleton
    return made
  }

  static func standIns(_ root: SCNNode) -> SCNNode {
    FlameField.shared.adopt(root)
    let holder = SCNNode()
    holder.name = "warmup"
    holder.position = park
    var seen = Set<String>()
    func stand(_ g: SCNGeometry, _ node: SCNNode, _ clear: CGFloat) {
      let looks = g.materials.map { "\(ObjectIdentifier($0).hashValue)" }.joined(separator: ",")
      let form = g.sources.map { "\($0.semantic.rawValue)\($0.componentsPerVector)\($0.bytesPerComponent)\($0.usesFloatComponents)" }.joined(separator: ",")
      let code = (g.shaderModifiers ?? [:]).map { "\($0.key.rawValue)\($0.value.hashValue)" }.sorted().joined()
      guard seen.insert("\(looks)|\(form)|\(code)|\(node.castsShadow)|\(node.categoryBitMask)|\(clear < 1)|\(node.skinner != nil)").inserted else { return }
      let copy = SCNNode(geometry: filled(g))
      copy.skinner = jointed(node.skinner, copy.geometry!)
      copy.castsShadow = node.castsShadow
      copy.categoryBitMask = node.categoryBitMask
      copy.renderingOrder = node.renderingOrder
      copy.opacity = clear
      holder.addChildNode(copy)
    }
    func walk(_ node: SCNNode, _ hidden: Bool, _ clear: CGFloat) {
      let hidden = hidden || node.isHidden, clear = clear * node.opacity
      if let g = node.geometry {
        if hidden || clear < 0.01 || g.elements.contains(where: empty) || wanting(g) {
          let fades = hidden && clear > 0.99 && g.materials.contains { !$0.writesToDepthBuffer }
          stand(g, node, clear < 0.01 ? 1 : clear)
          if clear < 0.01 || fades { stand(g, node, 0.5) }
        }
        for level in g.levelsOfDetail ?? [] { if let g = level.geometry { stand(g, node, clear < 0.01 ? 1 : clear) } }
      }
      node.childNodes.forEach { walk($0, hidden, clear) }
    }
    walk(root, false, 1)
    lateOnes().forEach(holder.addChildNode)
    made = holder.childNodes.count
    return holder
  }

  static func inTurn(_ list: [SCNNode], most: Int = 48) -> [[SCNNode]] {
    var outlines = Set<String>(), looks = Set<String>()
    var turns: [[SCNNode]] = [[], [], []]
    func code(_ parts: [SCNShaderModifierEntryPoint: String]?, _ wanted: (SCNShaderModifierEntryPoint) -> Bool = { _ in true }) -> String {
      (parts ?? [:]).filter { wanted($0.key) }.map { "\($0.key.rawValue)\($0.value.hashValue)" }.sorted().joined()
    }
    for node in list {
      guard let g = node.geometry else { continue }
      let form = g.sources.map { "\($0.semantic.rawValue)\($0.componentsPerVector)\($0.bytesPerComponent)" }.joined(separator: ",") + code(g.shaderModifiers)
      let outline = form + g.materials.map { code($0.shaderModifiers) { $0 == .geometry } }.joined(separator: ",") + "\(node.castsShadow)"
      let look = form + g.materials.map { "\(code($0.shaderModifiers))\($0.lightingModel.rawValue)\($0.blendMode.rawValue)" }.joined(separator: ",") + "\(node.castsShadow)\(node.opacity < 1)"
      let first = looks.insert(look).inserted
      turns[outlines.insert(outline).inserted ? 0 : first ? 1 : 2].append(node)
    }
    return turns.flatMap { turn in stride(from: 0, to: turn.count, by: most).map { Array(turn[$0..<min(turn.count, $0 + most)]) } }
  }

  private(set) static var share = 0.0

  static func begin(_ view: SCNView, _ scene: SCNScene, told: @escaping (Double) -> Void = { _ in }, then: @escaping () -> Void = {}) {
    self.view = view
    self.scene = scene
    let holder = standIns(scene.rootNode), turns = inTurn(holder.childNodes)
    holder.childNodes.forEach { $0.removeFromParentNode() }
    busy = true
    share = 0
    SCNTransaction.flush()
    let thread = Thread {
      scene.rootNode.addChildNode(holder)
      let rounds = 1 + turns.count
      for k in 0..<rounds {
        if k > 0 { turns[k - 1].forEach(holder.addChildNode) }
        SCNTransaction.flush()
        _ = view.prepare(scene, shouldAbortBlock: nil)
        DispatchQueue.main.async {
          share = Double(k + 1) / Double(rounds)
          told(share)
        }
      }
      holder.removeFromParentNode()
      SCNTransaction.flush()
      DispatchQueue.main.async {
        busy = false
        then()
        follow()
      }
    }
    thread.name = "warmup"
    thread.qualityOfService = .userInitiated
    thread.stackSize = 4 << 20
    thread.start()
  }

  static func run(_ view: SCNView, _ scene: SCNScene, waiting: Bool = false, then: (() -> Void)? = nil) {
    self.view = view
    self.scene = scene
    let holder = standIns(scene.rootNode)
    busy = true
    func done() {
      busy = false
      then?()
      follow()
    }
    if waiting {
      scene.rootNode.addChildNode(holder)
      _ = view.prepare(scene, shouldAbortBlock: nil)
      holder.removeFromParentNode()
      done()
    } else {
      build(view, scene, holder, then: done)
    }
  }
}

final class Curtain: NSView {
  private let track = CALayer(), line = CALayer()
  private var share = 0.0

  override init(frame: NSRect) {
    super.init(frame: frame)
    autoresizingMask = [.width, .height]
    wantsLayer = true
    layer?.backgroundColor = CGColor(srgbRed: 0.039, green: 0.067, blue: 0.086, alpha: 1)
    track.backgroundColor = CGColor(srgbRed: 1, green: 0.961, blue: 0.851, alpha: 0.12)
    line.backgroundColor = CGColor(srgbRed: 1, green: 0.769, blue: 0.329, alpha: 1)
    line.anchorPoint = .zero
    layer?.addSublayer(track)
    layer?.addSublayer(line)
    place()
    setAccessibilityElement(true)
    setAccessibilityRole(.progressIndicator)
    setAccessibilityLabel("Loading")
    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
    let breath = CABasicAnimation(keyPath: "opacity")
    breath.fromValue = 1
    breath.toValue = 0.5
    breath.duration = 1.4
    breath.autoreverses = true
    breath.repeatCount = .infinity
    breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    line.add(breath, forKey: "breath")
  }

  required init?(coder: NSCoder) { nil }

  override var acceptsFirstResponder: Bool { true }
  override func keyDown(with event: NSEvent) {}
  override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    place()
    CATransaction.commit()
  }

  private func place() {
    let wide = min(280, bounds.width * 0.3), at = CGPoint(x: ((bounds.width - wide) / 2).rounded(), y: (bounds.height * 0.42).rounded())
    track.frame = CGRect(x: at.x, y: at.y, width: wide, height: 2)
    line.bounds = CGRect(x: 0, y: 0, width: wide * share, height: 2)
    line.position = at
  }

  func show(_ value: Double) {
    share = max(share, min(1, value))
    setAccessibilityValue(share)
    CATransaction.begin()
    CATransaction.setAnimationDuration(0.5)
    place()
    CATransaction.commit()
    CATransaction.flush()
  }

  func lift(_ ready: @escaping () -> Bool) {
    let from = CACurrentMediaTime()
    Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [self] timer in
      guard ready() || CACurrentMediaTime() - from > 3 else { return }
      timer.invalidate()
      NSAnimationContext.runAnimationGroup({ context in
        context.duration = 0.6
        animator().alphaValue = 0
      }, completionHandler: { self.removeFromSuperview() })
    }
  }
}
