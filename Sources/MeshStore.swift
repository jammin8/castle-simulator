import Metal
import SceneKit

enum MeshStore {
  nonisolated(unsafe) private static var cornersKey: UInt8 = 0
  nonisolated(unsafe) private static var partsKey: UInt8 = 0

  static func corners(_ element: SCNGeometryElement) -> MTLBuffer? { objc_getAssociatedObject(element, &cornersKey) as? MTLBuffer }

  static func geometry(_ sources: [SCNGeometrySource], _ elements: [SCNGeometryElement]) -> SCNGeometry {
    let whole = SCNGeometry(sources: sources, elements: elements)
    objc_setAssociatedObject(whole, &partsKey, elements, .OBJC_ASSOCIATION_RETAIN)
    return whole
  }

  private static func tie(_ element: SCNGeometryElement, _ buffer: MTLBuffer) -> SCNGeometryElement {
    objc_setAssociatedObject(element, &cornersKey, buffer, .OBJC_ASSOCIATION_RETAIN)
    return element
  }

  static let device = MTLCreateSystemDefaultDevice()

  static func buffer<T>(_ values: UnsafeBufferPointer<T>) -> MTLBuffer? {
    guard let base = values.baseAddress, values.count > 0 else { return nil }
    return device?.makeBuffer(bytes: base, length: values.count * MemoryLayout<T>.stride, options: .storageModeShared)
  }

  static func source<T>(_ values: [T], _ semantic: SCNGeometrySource.Semantic, _ format: MTLVertexFormat) -> SCNGeometrySource? {
    values.withUnsafeBufferPointer { raw in
      buffer(raw).map { SCNGeometrySource(buffer: $0, vertexFormat: format, semantic: semantic, vertexCount: values.count, dataOffset: 0, dataStride: MemoryLayout<T>.stride) }
    }
  }

  static func element(_ indices: [UInt32], vertices: Int, primitive: SCNGeometryPrimitiveType = .triangles) -> SCNGeometryElement? {
    guard !indices.isEmpty, let device else { return nil }
    let count = primitive == .triangles ? indices.count / 3 : primitive == .triangleStrip ? indices.count - 2 : primitive == .line ? indices.count / 2 : indices.count
    if vertices <= 0xFFFF {
      guard let made = device.makeBuffer(length: indices.count * 2, options: .storageModeShared) else { return nil }
      let out = made.contents().bindMemory(to: UInt16.self, capacity: indices.count)
      indices.withUnsafeBufferPointer { from in for i in 0..<from.count { out[i] = UInt16(truncatingIfNeeded: from[i]) } }
      return tie(SCNGeometryElement(buffer: made, primitiveType: primitive, primitiveCount: count, bytesPerIndex: 2), made)
    }
    return indices.withUnsafeBufferPointer { raw in
      buffer(raw).map { tie(SCNGeometryElement(buffer: $0, primitiveType: primitive, primitiveCount: count, bytesPerIndex: 4), $0) }
    }
  }
}
