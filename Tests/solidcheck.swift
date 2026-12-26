import AppKit
import SceneKit

@main
enum SolidCheck {
    @MainActor
    static func main() {
        var wrong = 0
        func check(_ name: String, _ solid: Bool, _ change: (SCNMaterial) -> Void) {
            let root = SCNNode(), node = SCNNode(geometry: SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0)), m = SCNMaterial()
            m.lightingModel = .physicallyBased
            change(m)
            let before = m.blendMode
            node.name = name
            node.geometry?.materials = [m]
            root.addChildNode(node)
            let seen = FlameField.unsolid(root) == [m.name ?? name]
            FlameField.shared.adopt(root)
            let good = solid ? seen && m.blendMode == .replace && FlameField.unsolid(root).isEmpty : !seen && m.blendMode == before
            print("\(good ? "good " : "WRONG") \(name)")
            if !good { wrong += 1 }
        }
        check("plain stone", true) { _ in }
        check("stone with its own shader", true) { $0.shaderModifiers = [.surface: "_surface.diffuse.rgb *= 0.5;"] }
        check("stone already solid", false) { $0.blendMode = .replace }
        check("smoke", false) { $0.writesToDepthBuffer = false }
        check("sparks", false) { $0.blendMode = .add }
        check("glass", false) { $0.transparency = 0.3 }
        check("veil", false) { $0.shaderModifiers = [.surface: "#pragma transparent\n#pragma body\n_surface.diffuse.a = 0.5;"] }
        check("arrow that fades", false) { $0.name = "fades" }
        check("hidden shadow caster", false) { $0.colorBufferWriteMask = [] }
        check("painted light", false) { $0.lightingModel = .constant }
        print(wrong == 0 ? "PASS solid" : "FAIL solid: \(wrong) wrong")
        exit(wrong == 0 ? 0 : 1)
    }
}
