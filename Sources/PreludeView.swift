import AppKit
import SceneKit
import simd

final class PreludeView {
    private(set) var root = SCNNode()

    private let scene: SCNScene
    private let ground: (Double, Double) -> Double
    private let torches = SCNNode()
    private let arrows = SCNNode()
    private let glow = SCNLight()
    private let glowNode = SCNNode()
    private var brands: [Int: [Brand]] = [:]
    private var lamps: [SCNNode] = []
    private var flights: [Flight] = []
    private var leaves: [(node: SCNNode, gate: SCNNode, lane: Int, side: Double, turn: Double)] = []
    private var volley: Double?
    private var clock = 0.0

    private struct Brand {
        let node: SCNNode
        let flame: SCNNode
        let offset: SIMD3<Double>
        let phase: Double
    }

    private struct Flight {
        let node: SCNNode
        let from: SIMD3<Double>
        let to: SIMD3<Double>
        let delay: Double
        let time: Double
    }

    init(scene: SCNScene, ground: @escaping (Double, Double) -> Double = { _, _ in 0 }) {
        self.scene = scene
        self.ground = ground
        root.name = "prelude"
        root.castsShadow = false
        for node in [torches, arrows, glowNode] { root.addChildNode(node) }
        glow.type = .directional
        glow.castsShadow = false
        glow.color = LightScale.color(2500)
        glow.intensity = 0
        glowNode.light = glow
        glowNode.position = SCNVector3(-80, 26, 40)
        glowNode.look(at: SCNVector3(0, 0, 10))
        scene.rootNode.addChildNode(root)
        kindle()
    }

    func reset() {
        root.isHidden = false
        volley = nil
        arrows.childNodes.forEach { $0.removeFromParentNode() }
        flights = []
        hang()
    }

    func update(_ p: Prelude, troops: [SCNNode], dt: Double) {
        let step = min(0.1, max(0, dt))
        clock += step
        for (id, node) in troops.enumerated() where id < p.berths.count && p.stage != .battle {
            let at = p.pose(id)
            node.position.y = CGFloat(ground(at.x, at.z))
        }
        march(p)
        shut(p)
        glow.intensity = LightScale.distantIntensity(1.2 * p.dusk)
        glowNode.isHidden = p.dusk <= 0
        loose(p, step)
    }

    var finished: Bool { volley.map { $0 > 6 } ?? false }

    private static func paint(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> CGImage {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        body(c)
        return c.makeImage()!
    }

    private static let fire = paint(96, 192) { c in
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        for (width, height, color) in [(0.9, 1.0, [1.0, 0.24, 0.04, 0.5]), (0.62, 0.8, [1.0, 0.5, 0.12, 0.8]), (0.34, 0.52, [1.0, 0.86, 0.5, 1.0])] {
            let w = 96 * width * 0.5, h = 176 * height
            c.saveGState()
            c.setShadow(offset: .zero, blur: 12, color: CGColor(colorSpace: space, components: color.map { CGFloat($0) }))
            c.setFillColor(CGColor(colorSpace: space, components: color.map { CGFloat($0) })!)
            c.move(to: CGPoint(x: 48, y: 8))
            c.addCurve(to: CGPoint(x: 48, y: 8 + h * 0.95), control1: CGPoint(x: 48 + w * 1.7, y: 14 + h * 0.12), control2: CGPoint(x: 48 + w * 0.3, y: 8 + h * 0.6))
            c.addCurve(to: CGPoint(x: 48, y: 8), control1: CGPoint(x: 48 - w * 0.5, y: 8 + h * 0.62), control2: CGPoint(x: 48 - w * 1.7, y: 14 + h * 0.12))
            c.fillPath()
            c.restoreGState()
        }
    }

    private let pole = SCNCylinder(radius: 0.02, height: 0.62)
    private let plane = SCNPlane(width: 0.19, height: 0.36)
    private var dice = Prelude.Chance(71)

    private func kindle() {
        pole.radialSegmentCount = 6
        pole.firstMaterial?.lightingModel = .physicallyBased
        pole.firstMaterial?.diffuse.contents = NSColor(srgbRed: 0.16, green: 0.11, blue: 0.07, alpha: 1)
        pole.firstMaterial?.roughness.contents = 0.95
        let m = plane.firstMaterial!
        m.lightingModel = .constant
        m.diffuse.contents = Self.fire
        m.diffuse.intensity = 1.5
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        for _ in 0..<3 {
            let node = SCNNode()
            node.light = LightScale.flame(LightScale.torchCandela * 3)
            node.light?.castsShadow = false
            torches.addChildNode(node)
            lamps.append(node)
        }
    }

    private func light(_ ids: [Int]) {
        for id in ids where brands[id] == nil {
            brands[id] = (0..<4).map { n in
                let node = SCNNode(geometry: pole)
                node.castsShadow = false
                let flame = SCNNode(geometry: plane)
                flame.position.y = 0.45
                flame.castsShadow = false
                flame.renderingOrder = 60
                let face = SCNBillboardConstraint()
                face.freeAxes = .Y
                flame.constraints = [face]
                node.addChildNode(flame)
                torches.addChildNode(node)
                let side = n % 2 == 0 ? -1.0 : 1.0
                return Brand(node: node, flame: flame, offset: SIMD3(side * (2.3 + dice.spread(0.2)), 1.0 + dice.spread(0.06), (n < 2 ? -1.7 : 1.5) + dice.spread(0.3)), phase: dice.next() * 40)
            }
        }
    }

    private func march(_ p: Prelude) {
        let host = p.berths.filter(\.attacker).map(\.id)
        light(host)
        let fade = max(0, 1 - (volley ?? 0) / 5)
        torches.isHidden = fade <= 0
        guard fade > 0 else { return }
        for (id, group) in brands {
            let at = p.pose(id), level = p.torch(id) * fade
            let lift = ground(at.x, at.z)
            for b in group {
                b.node.isHidden = level <= 0
                b.node.position = SCNVector3(at.x + b.offset.x, lift + b.offset.y + (at.moving ? 0.03 * sin(clock * 7.4 + b.phase) : 0), at.z + b.offset.z)
                let t = clock * 9 + b.phase
                let flicker = 1 + 0.13 * sin(t) + 0.09 * sin(t * 2.3 + 1)
                b.flame.scale = SCNVector3(level * (0.92 + 0.1 * sin(t * 1.7)), level * flicker, 1)
                b.flame.opacity = CGFloat(min(1, level * 1.4))
            }
        }
        let order = host.filter { p.pose($0).here }.sorted { p.pose($0).z < p.pose($1).z }
        let base = LightScale.pointIntensity(LightScale.torchCandela * 3)
        for (n, lamp) in lamps.enumerated() {
            let near = order.filter { id in
                let x = p.pose(id).x
                return (x < -15 ? 0 : x > 15 ? 2 : 1) == n
            }
            guard !near.isEmpty else { lamp.light?.intensity = 0; continue }
            let weight = near.map { p.torch($0) * fade }.reduce(0, +) / Double(near.count)
            let front = near.prefix(3)
            let x = front.map { p.pose($0).x }.reduce(0, +) / Double(front.count), z = front.map { p.pose($0).z }.reduce(0, +) / Double(front.count)
            let old = lamp.simdPosition
            let next = SIMD3(Float(x), Float(ground(x, z) + 3), Float(z))
            lamp.simdPosition = simd_distance(old, next) > 25 ? next : old + (next - old) * 0.06
            lamp.light?.intensity = base * CGFloat(weight * (0.93 + 0.07 * sin(clock * 11 + Double(n) * 2)))
        }
    }

    private func hang() {
        for leaf in leaves {
            leaf.node.removeFromParentNode()
            leaf.gate.isHidden = false
        }
        leaves = []
    }

    private func shut(_ p: Prelude) {
        if p.stage == .battle {
            if !leaves.isEmpty { hang() }
            return
        }
        if leaves.isEmpty {
            for node in scene.rootNode.childNodes {
                guard let g = node.geometry, let gate = Site.gates.prefix(3).first(where: { hypot($0.at.x - Double(node.position.x), $0.at.z - Double(node.position.z)) < 0.01 }),
                      abs(Double(node.position.y) - (Site.gateSills[gate.id] ?? 0)) < 0.01, node.light == nil else { continue }
                let (low, high) = g.boundingBox, width = CGFloat(gate.width), out = Site.course.legs[Site.course.gates[gate.id]].out
                let turn = atan2(out.x, out.z)
                guard g.elements.count == 2, high.x - low.x > width - 1, high.x - low.x < width + 8, high.y > (Site.gateHeights[gate.id].map { CGFloat($0) } ?? 6) - 2, high.y < 10, node.childNodes.isEmpty else { continue }
                for side in [-1.0, 1.0] {
                    let copy = g.copy() as! SCNGeometry
                    copy.materials = g.materials.map { old in
                        let m = old.copy() as! SCNMaterial
                        var parts = old.shaderModifiers ?? [:]
                        let cut = "float4 leafPlace = scn_node.inverseModelViewTransform * float4(_surface.position, 1.0);\nif (leafPlace.x * \(side) < 0.0) discard_fragment();\n"
                        let body = parts[.surface] ?? ""
                        parts[.surface] = body.contains("#pragma body") ? body.replacingOccurrences(of: "#pragma body", with: "#pragma body\n" + cut) : cut + body
                        m.shaderModifiers = parts
                        return m
                    }
                    let leaf = SCNNode(geometry: copy)
                    let hinge = side * (gate.width / 2 - 0.05)
                    leaf.pivot = SCNMatrix4MakeTranslation(CGFloat(hinge), 0, 0)
                    leaf.position = SCNVector3(gate.at.x + cos(turn) * hinge, Double(node.position.y), gate.at.z - sin(turn) * hinge)
                    leaf.castsShadow = true
                    scene.rootNode.addChildNode(leaf)
                    leaves.append((leaf, node, gate.id, side, turn))
                }
            }
        }
        for leaf in leaves {
            let open = p.gateOpen(leaf.lane)
            leaf.gate.isHidden = open > 0
            leaf.node.isHidden = open <= 0
            leaf.node.eulerAngles.y = CGFloat(leaf.turn - leaf.side * open * 1.45)
        }
    }

    private func loose(_ p: Prelude, _ dt: Double) {
        guard p.stage == .battle else { return }
        guard let age = volley else {
            volley = 0
            string()
            return
        }
        let now = age + dt
        volley = now
        guard !flights.isEmpty else { return }
        for f in flights {
            let t = (now - f.delay) / f.time
            f.node.isHidden = t < 0
            guard t > 0 else { continue }
            let s = min(1, t), span = f.to - f.from, peak = 4.905 * f.time * f.time / 4
            f.node.simdPosition = SIMD3<Float>(f.from + span * s + SIMD3(0, 4 * peak * s * (1 - s), 0))
            let slope = simd_normalize(SIMD3<Float>(span + SIMD3(0, 4 * peak * (1 - 2 * s), 0)))
            f.node.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: slope)
            if now > 5 { f.node.opacity = CGFloat(max(0, 6 - now)) }
        }
        if now > 6 {
            arrows.childNodes.forEach { $0.removeFromParentNode() }
            flights = []
            root.isHidden = true
        }
    }

    private func string() {
        let shaft = SCNCylinder(radius: 0.022, height: 0.85)
        shaft.radialSegmentCount = 5
        shaft.firstMaterial?.lightingModel = .physicallyBased
        shaft.firstMaterial?.diffuse.contents = NSColor(srgbRed: 0.5, green: 0.42, blue: 0.32, alpha: 1)
        shaft.firstMaterial?.roughness.contents = 0.85
        for shot in Prelude.shots() {
            let node = SCNNode(geometry: shaft)
            node.castsShadow = false
            node.isHidden = true
            arrows.addChildNode(node)
            flights.append(Flight(node: node, from: shot.from, to: shot.to, delay: shot.delay, time: shot.time))
        }
    }
}
