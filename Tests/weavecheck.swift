import AppKit
import Metal
import QuartzCore
import SceneKit
import simd

@main
struct Check {
  static let device = MTLCreateSystemDefaultDevice()!
  static let queue = device.makeCommandQueue()!
  static let wide = 800, high = 500
  static var bad = 0

  static func say(_ ok: Bool, _ text: String) {
    if !ok { bad += 1 }
    print(ok ? "ok  " : "BAD ", text)
  }

  static let source = """
  #include <metal_stdlib>
  using namespace metal;
  struct Corner { float4 position [[attribute(0)]]; };
  struct Ray { float4 position [[position]]; float2 uv; };
  struct Knobs { float4 weaveRect; float4x4 weaveTint; float4 weaveGain; };
  constexpr sampler tap(coord::normalized, address::clamp_to_edge, filter::linear);
  vertex Ray whole(Corner v [[stage_in]]) { Ray r; r.position = float4(v.position.xy, 0.0, 1.0); r.uv = float2(v.position.x * 0.5 + 0.5, 0.5 - v.position.y * 0.5); return r; }
  vertex Ray moved(Corner v [[stage_in]], constant Knobs &k [[buffer(1)]]) {
    Ray r; float2 p = mix(k.weaveRect.xy, k.weaveRect.zw, v.position.xy * 0.5 + 0.5);
    r.position = float4(p, 0.0, 1.0); r.uv = float2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5); return r;
  }
  fragment float4 thinned(Ray r [[stage_in]], constant Knobs &k [[buffer(0)]], texture3d<float> weaveGas [[texture(0)]], depth2d<float> deep [[texture(1)]]) {
    float d = deep.sample(tap, r.uv);
    return k.weaveTint * float4(r.uv, d * 40.0, 1.0) * weaveGas.sample(tap, float3(r.uv, 0.5)) * k.weaveGain.y;
  }
  fragment float4 same(Ray r [[stage_in]], texture2d<float> from [[texture(0)]]) { return from.read(uint2(r.position.xy)); }
  fragment float4 blend(Ray r [[stage_in]], constant Knobs &k [[buffer(0)]], texture2d<float> back [[texture(0)]], texture2d<float> smoke [[texture(1)]]) {
    return back.read(uint2(r.position.xy)) * k.weaveGain.x + smoke.sample(tap, r.uv);
  }
  fragment float4 patch(Ray r [[stage_in]], constant Knobs &k [[buffer(0)]], texture2d<float> back [[texture(0)]], texture2d<float> smoke [[texture(1)]]) {
    float4 c = back.read(uint2(r.position.xy));
    float2 p = float2(r.uv.x * 2.0 - 1.0, 1.0 - r.uv.y * 2.0);
    bool in = all(p >= k.weaveRect.xy) && all(p <= k.weaveRect.zw);
    return in ? c * k.weaveGain.x + smoke.sample(tap, r.uv) : c;
  }
  """

  static let plan = list(apart: false)

  static func list(apart: Bool) -> [String: Any] {
    let all = ["weaveRect": "weaveRect", "weaveTint": "weaveTint", "weaveGain": "weaveGain"]
    func quad(_ v: String, _ f: String, _ out: String, _ inputs: [String: String], keep: Bool = false) -> [String: Any] {
      var p: [String: Any] = ["draw": "DRAW_QUAD", "metalVertexShader": v, "metalFragmentShader": f, "inputs": inputs, "outputs": ["color": out]]
      if keep { p["colorStates"] = ["clear": false] }
      return p
    }
    return [
      "sequence": ["scene", "weaveHalf", "weaveCopy", "weaveBlend", "last"],
      "passes": [
        "scene": ["draw": "DRAW_SCENE", "inputs": [String: String](), "outputs": ["color": "base", "depth": "deepness"], "colorStates": ["clear": true, "clearColor": "sceneBackground"], "depthStates": ["clear": true]],
        "weaveHalf": quad("moved", "thinned", "small", all.merging(["weaveGas": "weaveGas", "deep": "deepness"]) { $1 }),
        "weaveCopy": quad("moved", "same", "copied", all.merging(["from": "base"]) { $1 }),
        "weaveBlend": apart ? quad("whole", "patch", "mixed", all.merging(["back": "base", "smoke": "small"]) { $1 }) : quad("moved", "blend", "base", all.merging(["back": "copied", "smoke": "small"]) { $1 }, keep: true),
        "last": quad("whole", "same", "COLOR", ["from": apart ? "mixed" : "base"]),
      ],
      "targets": [
        "base": ["type": "color", "format": "rgba16f"], "deepness": ["type": "depth"], "copied": ["type": "color", "format": "rgba16f"], "mixed": ["type": "color", "format": "rgba16f"],
        "small": ["type": "color", "format": "rgba16f", "scaleFactor": 0.5],
      ],
      "symbols": ["weaveRect": ["type": "vec4"], "weaveGain": ["type": "vec4"], "weaveTint": ["type": "mat4"], "weaveGas": ["type": "sampler2D"]],
    ]
  }

  static func texture(_ format: MTLPixelFormat) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: wide, height: high, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]
    d.storageMode = .shared
    return device.makeTexture(descriptor: d)!
  }

  static func read(_ t: MTLTexture) -> [Float] {
    var v = [Float16](repeating: 0, count: wide * high * 4)
    v.withUnsafeMutableBytes { t.getBytes($0.baseAddress!, bytesPerRow: wide * 8, from: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0) }
    return v.map(Float.init)
  }

  static func apart(_ a: [Float], _ b: [Float]) -> (most: Float, off: Int) {
    var most: Float = 0, off = 0
    for i in a.indices where i % 4 != 3 {
      let d = abs(a[i] - b[i])
      most = max(most, d)
      if d > 0.004 { off += 1 }
    }
    return (most, off)
  }

  static func main() {
    setvbuf(stdout, nil, _IONBF, 0)
    let scene = SCNScene(), eye = SCNNode()
    scene.background.contents = NSColor(red: 0.1, green: 0.12, blue: 0.2, alpha: 1)
    eye.camera = SCNCamera()
    eye.camera?.zNear = 0.2
    eye.camera?.zFar = 300
    scene.rootNode.addChildNode(eye)
    for i in 0..<5 {
      let box = SCNBox(width: 1.4, height: 1.4, length: 1.4, chamferRadius: 0)
      box.firstMaterial?.lightingModel = .constant
      box.firstMaterial?.diffuse.contents = NSColor(red: 0.2 + 0.15 * Double(i), green: 0.5, blue: 0.3, alpha: 1)
      let n = SCNNode(geometry: box)
      n.position = SCNVector3(Double(i) * 1.7 - 3.4, 0, -4 - Double(i))
      scene.rootNode.addChildNode(n)
    }
    let shape = MTLTextureDescriptor()
    shape.textureType = .type3D
    shape.pixelFormat = .rgba16Float
    (shape.width, shape.height, shape.depth) = (4, 4, 2)
    shape.usage = .shaderRead
    shape.storageMode = .shared
    let gas = device.makeTexture(descriptor: shape)!
    var cells = [Float16](repeating: 0, count: 4 * 4 * 2 * 4)
    for i in cells.indices { cells[i] = Float16((i * 37) % 11) / 11 }
    gas.replace(region: MTLRegionMake3D(0, 0, 0, 4, 4, 2), mipmapLevel: 0, slice: 0, withBytes: cells, bytesPerRow: 32, bytesPerImage: 128)
    let rect = SIMD4<Float>(-0.6, -0.5, 0.35, 0.7), gain = SIMD4<Float>(0.7, 0.4, 0, 0)
    let tint = simd_float4x4(SIMD4(0.8, 0.1, 0, 0), SIMD4(0, 0.5, 0.3, 0), SIMD4(0.2, 0, 0.6, 0), SIMD4(0.05, 0.1, 0.2, 1))

    guard let chain = PresentChain(device: device, source: source, plan: plan) else {
      say(false, "the list does not build")
      exit(1)
    }
    chain.set(gas, for: "weaveGas")
    say(chain.missing == ["weaveGain", "weaveRect", "weaveTint"], "members of a settings block are asked for by name: \(chain.missing)")
    let renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = scene
    renderer.pointOfView = eye
    let stage = PresentStage(device: device, shape: .init(width: wide, height: high, scale: 1, samples: 1, deep: true))!
    func ours(_ other: PresentChain? = nil) -> [Float] {
      let chain = other ?? chain
      let target = texture(.rgba16Float), c = queue.makeCommandBuffer()!
      SCNTransaction.flush()
      stage.draw(renderer, at: 1, in: c)
      chain.run(color: stage.color, depth: stage.depth!, in: c) { target }
      c.commit()
      c.waitUntilCompleted()
      return read(target)
    }
    let bare = ours()
    chain.set(value: rect, for: "weaveRect")
    chain.set(value: gain, for: "weaveGain")
    chain.set(value: tint, for: "weaveTint")
    say(chain.missing.isEmpty, "nothing missing any more: \(chain.missing)")
    let full = ours()

    let technique = SCNTechnique(dictionary: plan)!
    technique.library = try! device.makeLibrary(source: source, options: nil)
    func put(_ technique: SCNTechnique) {
      technique.setValue(NSValue(scnVector4: SCNVector4(rect)), forKey: "weaveRect")
      technique.setValue(NSValue(scnVector4: SCNVector4(gain)), forKey: "weaveGain")
      technique.setValue(NSValue(scnMatrix4: SCNMatrix4(tint)), forKey: "weaveTint")
      technique.setObject(SCNMaterialProperty(contents: gas), forKeyedSubscript: "weaveGas" as NSString)
    }
    eye.camera?.technique = technique
    put(eye.camera!.technique!)
    let other = SCNRenderer(device: device, options: nil)
    other.scene = scene
    other.pointOfView = eye
    let target = texture(.rgba16Float)
    for k in 0..<30 {
      put(eye.camera!.technique!)
      SCNTransaction.flush()
      let c = queue.makeCommandBuffer()!, p = MTLRenderPassDescriptor()
      p.colorAttachments[0].texture = target
      p.colorAttachments[0].loadAction = .clear
      p.colorAttachments[0].storeAction = .store
      other.render(atTime: 1 + Double(k), viewport: CGRect(x: 0, y: 0, width: wide, height: high), commandBuffer: c, passDescriptor: p)
      c.commit()
      c.waitUntilCompleted()
    }
    eye.camera?.technique = nil
    let theirs = read(target)
    let b = apart(full, bare)
    say(b.off > 20000, "the woven passes change the picture: \(b.off) values")
    var inside = 0, edge = 0, worst: Float = 0
    let left = (rect.x * 0.5 + 0.5) * Float(wide), right = (rect.z * 0.5 + 0.5) * Float(wide), top = (0.5 - rect.w * 0.5) * Float(high), low = (0.5 - rect.y * 0.5) * Float(high)
    for y in 0..<high { for x in 0..<wide {
      let i = (y * wide + x) * 4, d = (0..<3).map { abs(full[i + $0] - theirs[i + $0]) }.max()!
      guard d > 0.004 else { continue }
      let border = min(abs(Float(x) - left), abs(Float(x) - right), abs(Float(y) - top), abs(Float(y) - low)) < 3
      if border { edge += 1 } else { inside += 1; worst = max(worst, d) }
    } }
    if apart(theirs, bare).off < 100 {
      print("note SceneKit did not take over its own numbers in this start, nothing to compare with")
    } else {
      say(inside == 0, "our runner against SceneKit's: \(inside) pixels differ, worst \(worst); \(edge) on the border, where SceneKit reads cells it never wrote")
    }

    chain.rest("weave", true)
    let quiet = ours()
    say(apart(quiet, bare).most == 0, "resting passes leave the scene as it is")
    chain.rest("weave", false)
    let back = apart(ours(), full)
    say(back.most == 0, "and come back as they were: \(back)")

    guard let split = PresentChain(device: device, source: source, plan: list(apart: true)) else {
      say(false, "the second list does not build")
      exit(1)
    }
    split.set(gas, for: "weaveGas")
    split.set(value: rect, for: "weaveRect")
    split.set(value: gain, for: "weaveGain")
    split.set(value: tint, for: "weaveTint")
    let mixed = apart(ours(split), full)
    say(mixed.off < 9000, "a pass that writes a picture of its own gives the same: \(mixed)")
    split.rest("weave", true)
    say(apart(ours(split), bare).most == 0, "while it rests, readers of its picture get the scene instead")
    split.rest("weave", false)
    say(apart(ours(split), full).off == mixed.off, "and its own again afterwards")

    chain.set(value: SIMD4<Float>(-1, -1, 1, 1), for: "weaveRect")
    let c = queue.makeCommandBuffer()!, late = texture(.rgba16Float)
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      stage.draw(renderer, at: 1, in: c)
      chain.run(color: stage.color, depth: stage.depth!, in: c) { late }
      c.commit()
      c.waitUntilCompleted()
      done.signal()
    }
    done.wait()
    say(apart(read(late), full).most == 0, "\(apart(read(late), full)) numbers set in a turn stay unseen by the drawing thread until the turn ends")
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    let wider = ours()
    say(apart(wider, full).off > 20000, "and are all there afterwards")
    exit(bad == 0 ? 0 : 1)
  }
}
