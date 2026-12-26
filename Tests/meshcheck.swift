import Metal
import SceneKit

@main enum MeshCheck {
    final class Weak {
        weak var element: SCNGeometryElement?
        weak var buffer: AnyObject?
        init(_ element: SCNGeometryElement, _ buffer: AnyObject?) { (self.element, self.buffer) = (element, buffer) }
    }

    static func make(_ corners: Int, _ vertices: Int) -> (SCNGeometry, Weak) {
        let points = (0..<max(3, min(vertices, 300))).map { SIMD3<Float>(Float($0), 0, 1) }
        let source = MeshStore.source(points, .vertex, .float3)!
        let element = MeshStore.element((0..<UInt32(corners)).map { $0 % 300 }, vertices: vertices)!
        return (MeshStore.geometry([source], [element]), Weak(element, MeshStore.corners(element)))
    }

    static func main() {
        var fails = 0
        func check(_ name: String, _ good: Bool, _ note: String) {
            print(good ? "ok  " : "BAD ", name, note)
            if !good { fails += 1 }
        }
        for (name, vertices, width) in [("two bytes", 300, 2), ("four bytes", 70_000, 4)] {
            let (g, _) = autoreleasepool { make(3000, vertices) }
            let kept = MeshStore.corners(g.elements[0])
            check("corners stay readable, \(name)", kept?.length == 3000 * width, "\(kept?.length ?? -1) bytes")
        }
        var seen: [Weak] = []
        let device = MeshStore.device!
        let before = device.currentAllocatedSize
        for _ in 0..<10_000 { autoreleasepool { seen.append(make(3000, 300).1) } }
        SCNTransaction.flush()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        let elements = seen.count { $0.element != nil }, buffers = seen.count { $0.buffer != nil }
        check("10,000 dropped geometries leave no element", elements == 0, "\(elements) left")
        check("10,000 dropped geometries leave no buffer", buffers == 0, "\(buffers) left")
        check("memory returns", device.currentAllocatedSize < before + 2_000_000, "\((device.currentAllocatedSize - min(before, device.currentAllocatedSize)) / 1024) KB more")
        var held: [SCNGeometry] = []
        for _ in 0..<100 { autoreleasepool { held.append(make(3000, 300).0) } }
        check("100 held geometries keep theirs", held.allSatisfy { MeshStore.corners($0.elements[0])?.length == 6000 }, "")
        exit(fails == 0 ? 0 : 1)
    }
}
