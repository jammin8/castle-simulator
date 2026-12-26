import CoreGraphics
import Foundation
import Metal

final class PresentChain {
  private enum Shape {
    case share(Double)
    case fixed(Int, Int)
  }

  private struct Goal {
    let format: MTLPixelFormat
    let shape: Shape
    let lasting: Bool
  }

  private struct Bind {
    let index: Int
    let source: String
    var size = 0
    var fields: [(at: Int, source: String)] = []
    var sources: [String] { fields.isEmpty ? [source] : fields.map(\.source) }
  }

  private final class Step {
    let name: String
    let target: String
    let keeps: Bool
    let vertex: MTLFunction
    let fragment: MTLFunction
    let inputs: [String: String]
    var states = [MTLPixelFormat: MTLRenderPipelineState]()
    var vertexMaps = [Bind](), fragmentMaps = [Bind](), vertexBytes = [Bind](), fragmentBytes = [Bind]()
    let pass = MTLRenderPassDescriptor()

    init(name: String, target: String, keeps: Bool, vertex: MTLFunction, fragment: MTLFunction, inputs: [String: String]) {
      self.name = name
      self.target = target
      self.keeps = keeps
      self.vertex = vertex
      self.fragment = fragment
      self.inputs = inputs
    }
  }

  static let output = "COLOR"
  private static let corners = 30

  let device: MTLDevice
  private(set) var faults = [String]()
  private let corner: MTLBuffer
  private var steps = [Step]()
  private var goals = [String: Goal]()
  private var made = [String: MTLTexture]()
  private var size = (0, 0)
  private var colorName = "", depthName = ""
  private let gate = NSLock()
  private var maps = [String: MTLTexture]()
  private var bytes = [String: [UInt8]]()
  private var nextMaps = [String: MTLTexture?](), nextBytes = [String: [UInt8]]()
  private var asleep = Set<String>(), nextAsleep: Set<String>?
  private var watcher: CFRunLoopObserver?
  private var running = false

  init?(device: MTLDevice, source: String, plan: [String: Any]) {
    self.device = device
    let quad: [SIMD4<Float>] = [SIMD4(-1, -1, 0, 1), SIMD4(3, -1, 0, 1), SIMD4(-1, 3, 0, 1), SIMD4(-1, -1, 0, 1), SIMD4(1, -1, 0, 1), SIMD4(-1, 1, 0, 1), SIMD4(1, 1, 0, 1)]
    guard let library = try? device.makeLibrary(source: source, options: nil),
      let corner = device.makeBuffer(bytes: quad, length: 112, options: .storageModeShared),
      let order = plan["sequence"] as? [String], let passes = plan["passes"] as? [String: [String: Any]]
    else { return nil }
    self.corner = corner
    for (name, raw) in plan["targets"] as? [String: [String: Any]] ?? [:] {
      guard raw["type"] as? String != "depth" else { continue }
      let shape: Shape
      if let words = (raw["size"] as? String)?.split(separator: "x").compactMap({ Int($0) }), words.count == 2 {
        shape = .fixed(words[0], words[1])
      } else {
        shape = .share((raw["scaleFactor"] as? NSNumber)?.doubleValue ?? 1)
      }
      goals[name] = Goal(format: PresentChain.format(raw["format"] as? String), shape: shape, lasting: raw["persistent"] as? Bool ?? false)
    }
    for name in order {
      guard let raw = passes[name], let out = raw["outputs"] as? [String: String], let target = out["color"] else { continue }
      if raw["draw"] as? String == "DRAW_SCENE" {
        colorName = target
        depthName = out["depth"] ?? ""
        continue
      }
      guard let v = library.makeFunction(name: raw["metalVertexShader"] as? String ?? ""), let f = library.makeFunction(name: raw["metalFragmentShader"] as? String ?? "") else {
        faults.append("\(name): shader not found")
        continue
      }
      let keeps = (raw["colorStates"] as? [String: Any])?["clear"] as? Bool == false
      steps.append(Step(name: name, target: target, keeps: keeps, vertex: v, fragment: f, inputs: raw["inputs"] as? [String: String] ?? [:]))
    }
    guard faults.isEmpty, !steps.isEmpty, steps.last?.target == PresentChain.output else { return nil }
    for step in steps {
      let formats = step.target == PresentChain.output ? [.rgba16Float, .bgra8Unorm_srgb] : [goals[step.target]?.format ?? .rgba16Float]
      for format in formats where !build(step, format) { faults.append("\(step.name): no pipeline") }
    }
    guard faults.isEmpty else { return nil }
    let watcher = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue, true, 3_000_000) { [weak self] _, _ in self?.turn() }
    CFRunLoopAddObserver(CFRunLoopGetMain(), watcher, .commonModes)
    self.watcher = watcher
  }

  deinit { if let watcher { CFRunLoopObserverInvalidate(watcher) } }

  func turn() {
    gate.withLock {
      for (name, map) in nextMaps { maps[name] = map }
      bytes.merge(nextBytes) { $1 }
      if let nextAsleep { asleep = nextAsleep }
      nextMaps.removeAll(keepingCapacity: true)
      nextBytes.removeAll(keepingCapacity: true)
      nextAsleep = nil
    }
  }

  private static func format(_ name: String?) -> MTLPixelFormat {
    switch name {
    case "r8": return .r8Unorm
    case "rg8": return .rg8Unorm
    case "r16f": return .r16Float
    case "rg16f": return .rg16Float
    case "r32f": return .r32Float
    case "rgba8": return .rgba8Unorm
    case "rgba32f": return .rgba32Float
    default: return .rgba16Float
    }
  }

  private func build(_ step: Step, _ format: MTLPixelFormat) -> Bool {
    let d = MTLRenderPipelineDescriptor()
    d.label = step.name
    d.vertexFunction = step.vertex
    d.fragmentFunction = step.fragment
    d.colorAttachments[0].pixelFormat = format
    let layout = MTLVertexDescriptor()
    layout.attributes[0].format = .float4
    layout.attributes[0].bufferIndex = PresentChain.corners
    layout.layouts[PresentChain.corners].stride = 16
    d.vertexDescriptor = layout
    var seen: MTLRenderPipelineReflection?
    guard let state = try? device.makeRenderPipelineState(descriptor: d, options: .bindingInfo, reflection: &seen), let seen else { return false }
    func names(_ list: [MTLBinding], _ type: MTLBindingType) -> [Bind] {
      list.filter { $0.type == type && $0.isUsed && $0.index != PresentChain.corners }.map { found in
        var bind = Bind(index: found.index, source: step.inputs[found.name] ?? found.name)
        if let block = found as? MTLBufferBinding, let members = block.bufferStructType?.members {
          bind.size = block.bufferDataSize
          bind.fields = members.map { ($0.offset, step.inputs[$0.name] ?? $0.name) }
        }
        return bind
      }
    }
    step.states[format] = state
    step.vertexMaps = names(seen.vertexBindings, .texture)
    step.fragmentMaps = names(seen.fragmentBindings, .texture)
    step.vertexBytes = names(seen.vertexBindings, .buffer)
    step.fragmentBytes = names(seen.fragmentBindings, .buffer)
    return true
  }

  func set(_ map: MTLTexture?, for name: String) {
    gate.withLock { if running && Thread.isMainThread { nextMaps[name] = .some(map) } else { maps[name] = map } }
  }

  func set<T>(value: T, for name: String) {
    withUnsafeBytes(of: value) { raw in
      gate.withLock { if running && Thread.isMainThread { nextBytes[name] = Array(raw) } else { bytes[name] = Array(raw) } }
    }
  }

  func rest(_ family: String, _ on: Bool) {
    gate.withLock {
      var now = nextAsleep ?? asleep
      if on { now.insert(family) } else { now.remove(family) }
      if now != asleep || nextAsleep != nil { nextAsleep = now }
    }
  }

  func picture(_ name: String) -> MTLTexture? { made[name] }

  var needs: [(pass: String, target: String, pictures: [String])] {
    steps.map { ($0.name, $0.target, ($0.vertexMaps + $0.fragmentMaps + $0.vertexBytes + $0.fragmentBytes).flatMap(\.sources)) }
  }

  var missing: [String] {
    let given = gate.withLock { Set(maps.keys).union(bytes.keys).union(nextMaps.keys).union(nextBytes.keys) }
    let known = given.union(goals.keys).union([colorName, depthName])
    return Set(steps.flatMap { ($0.vertexMaps + $0.fragmentMaps + $0.vertexBytes + $0.fragmentBytes).flatMap(\.sources) }).subtracting(known).sorted()
  }

  private func fit(_ w: Int, _ h: Int, _ commands: MTLCommandBuffer) {
    guard size != (w, h) else { return }
    size = (w, h)
    for (name, goal) in goals where name != colorName {
      let wide: Int, high: Int
      switch goal.shape {
      case .fixed(let a, let b): (wide, high) = (a, b)
      case .share(let s): (wide, high) = (max(1, Int(Double(w) * s)), max(1, Int(Double(h) * s)))
      }
      if let old = made[name], old.width == wide, old.height == high { continue }
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: goal.format, width: wide, height: high, mipmapped: false)
      d.usage = [.renderTarget, .shaderRead]
      d.storageMode = .private
      guard let texture = device.makeTexture(descriptor: d) else { continue }
      texture.label = name
      made[name] = texture
      let wipe = MTLRenderPassDescriptor()
      wipe.colorAttachments[0].texture = texture
      wipe.colorAttachments[0].loadAction = .clear
      wipe.colorAttachments[0].storeAction = .store
      commands.makeRenderCommandEncoder(descriptor: wipe)?.endEncoding()
    }
  }

  func run(color: MTLTexture, depth: MTLTexture, in commands: MTLCommandBuffer, last: () -> MTLTexture?) {
    if Thread.isMainThread { turn() }
    gate.withLock { running = true }
    fit(color.width, color.height, commands)
    let (maps, bytes, asleep) = gate.withLock { (self.maps, self.bytes, self.asleep) }
    var final: MTLTexture?
    var handed = [String: MTLTexture]()
    func texture(_ name: String) -> MTLTexture? {
      if let through = handed[name] { return through }
      if name == colorName { return color }
      if name == depthName { return depth }
      if let own = made[name] { return own }
      return maps[name]
    }
    func block(_ b: Bind) -> [UInt8]? {
      if b.fields.isEmpty { return bytes[b.source] }
      var all = [UInt8](repeating: 0, count: b.size)
      for (at, name) in b.fields {
        guard let raw = bytes[name] else { continue }
        let count = min(raw.count, b.size - at)
        all.replaceSubrange(at..<at + count, with: raw.prefix(count))
      }
      return all
    }
    for step in steps {
      if asleep.contains(where: step.name.hasPrefix) {
        if let own = made[step.target] {
          handed[step.target] = step.fragmentMaps.sorted { $0.index < $1.index }.lazy.compactMap { texture($0.source) }.first { $0.width == own.width && $0.height == own.height && $0 !== own && $0 !== depth }
        }
        continue
      }
      handed[step.target] = nil
      let target: MTLTexture?
      if step.target == PresentChain.output {
        final = final ?? last()
        target = final
      } else {
        target = step.target == colorName ? color : made[step.target]
      }
      guard let target, let state = step.states[target.pixelFormat] else { continue }
      let paint = step.pass.colorAttachments[0]!
      paint.texture = target
      paint.loadAction = step.keeps || (!step.vertexBytes.isEmpty && goals[step.target]?.lasting == true) ? .load : step.vertexBytes.isEmpty ? .dontCare : .clear
      paint.storeAction = .store
      defer { paint.texture = nil }
      guard let e = commands.makeRenderCommandEncoder(descriptor: step.pass) else { continue }
      e.label = step.name
      e.setRenderPipelineState(state)
      e.setVertexBuffer(corner, offset: 0, index: PresentChain.corners)
      for b in step.vertexMaps { e.setVertexTexture(texture(b.source), index: b.index) }
      for b in step.fragmentMaps { e.setFragmentTexture(texture(b.source), index: b.index) }
      for b in step.vertexBytes { if let raw = block(b) { e.setVertexBytes(raw, length: raw.count, index: b.index) } }
      for b in step.fragmentBytes { if let raw = block(b) { e.setFragmentBytes(raw, length: raw.count, index: b.index) } }
      if step.vertexBytes.isEmpty {
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      } else {
        e.drawPrimitives(type: .triangleStrip, vertexStart: 3, vertexCount: 4)
      }
      e.endEncoding()
    }
  }
}
