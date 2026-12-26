import Foundation
import Metal
import ObjectiveC
import QuartzCore

enum Builds {
  struct One { var from: Double; var to: Double; var what: String }
  typealias Raw = UnsafeMutableRawPointer
  private static let lock = NSLock()
  private static var all: [One] = []
  private static var open: [Int: (Double, String)] = [:]
  private static var next = 0

  private static func begin(_ what: String) -> Int {
    lock.withLock {
      next += 1
      open[next] = (CACurrentMediaTime(), what)
      return next
    }
  }
  private static func end(_ id: Int) {
    lock.withLock {
      guard let (from, what) = open.removeValue(forKey: id) else { return }
      all.append(One(from: from, to: CACurrentMediaTime(), what: what))
    }
  }

  static func during(_ a: Double, _ b: Double) -> [One] {
    lock.withLock {
      all.filter { $0.from < b && $0.to > a } + open.values.filter { $0.0 < b }.map { One(from: $0.0, to: b, what: $0.1 + " (still building)") }
    }
  }
  static func tell(_ found: [One]) -> String {
    var kinds: [String: (Int, Double)] = [:]
    for b in found { let old = kinds[b.what] ?? (0, 0); kinds[b.what] = (old.0 + 1, max(old.1, (b.to - b.from) * 1000)) }
    return kinds.sorted { $0.value.1 > $1.value.1 }.prefix(5).map { String(format: "%@ x%d, %.0f ms", $0.key, $0.value.0, $0.value.1) }.joined(separator: "; ")
  }

  private static func name(_ d: MTLRenderPipelineDescriptor) -> String {
    "pipeline \(d.label ?? "") \(d.vertexFunction?.name ?? "?")/\(d.fragmentFunction?.name ?? "-")"
  }
  private static func name(_ s: NSString) -> String {
    let text = s as String
    var sum: UInt32 = 2_166_136_261
    for b in text.utf8 { sum = (sum ^ UInt32(b)) &* 16_777_619 }
    return String(format: "library %08x of %d characters", sum, text.utf8.count)
  }

  static func watch() {
    guard let device = MTLCreateSystemDefaultDevice(), let kind = object_getClass(device) else { return }
    func swap(_ name: String, _ make: (IMP, Selector) -> Any) -> Bool {
      let s = NSSelectorFromString(name)
      guard let m = class_getInstanceMethod(kind, s) else { return false }
      let block = make(method_getImplementation(m), s)
      class_replaceMethod(kind, s, imp_implementationWithBlock(block), method_getTypeEncoding(m))
      return true
    }
    typealias Done = @convention(block) (Raw?, Raw?) -> Void
    let on = [
      swap("newLibraryWithSource:options:error:") { old, s in
        let call = unsafeBitCast(old, to: (@convention(c) (Raw, Selector, NSString, Raw?, Raw?) -> Raw?).self)
        let b: @convention(block) (Raw, NSString, Raw?, Raw?) -> Raw? = { me, text, o, e in
          let id = begin(name(text)); defer { end(id) }
          return call(me, s, text, o, e)
        }
        return b
      },
      swap("newLibraryWithSource:options:completionHandler:") { old, s in
        let call = unsafeBitCast(old, to: (@convention(c) (Raw, Selector, NSString, Raw?, @escaping Done) -> Void).self)
        let b: @convention(block) (Raw, NSString, Raw?, @escaping Done) -> Void = { me, text, o, done in
          let id = begin(name(text))
          call(me, s, text, o) { r, e in end(id); done(r, e) }
        }
        return b
      },
      swap("newRenderPipelineStateWithDescriptor:error:") { old, s in
        let call = unsafeBitCast(old, to: (@convention(c) (Raw, Selector, MTLRenderPipelineDescriptor, Raw?) -> Raw?).self)
        let b: @convention(block) (Raw, MTLRenderPipelineDescriptor, Raw?) -> Raw? = { me, d, e in
          let id = begin(name(d)); defer { end(id) }
          return call(me, s, d, e)
        }
        return b
      },
      swap("newRenderPipelineStateWithDescriptor:options:reflection:error:") { old, s in
        let call = unsafeBitCast(old, to: (@convention(c) (Raw, Selector, MTLRenderPipelineDescriptor, UInt, Raw?, Raw?) -> Raw?).self)
        let b: @convention(block) (Raw, MTLRenderPipelineDescriptor, UInt, Raw?, Raw?) -> Raw? = { me, d, o, r, e in
          let id = begin(name(d)); defer { end(id) }
          return call(me, s, d, o, r, e)
        }
        return b
      },
      swap("newRenderPipelineStateWithDescriptor:completionHandler:") { old, s in
        let call = unsafeBitCast(old, to: (@convention(c) (Raw, Selector, MTLRenderPipelineDescriptor, @escaping Done) -> Void).self)
        let b: @convention(block) (Raw, MTLRenderPipelineDescriptor, @escaping Done) -> Void = { me, d, done in
          let id = begin(name(d))
          call(me, s, d) { r, e in end(id); done(r, e) }
        }
        return b
      },
    ]
    say("watching shader builds: \(on.filter { $0 }.count) of \(on.count) ways")
  }
}
