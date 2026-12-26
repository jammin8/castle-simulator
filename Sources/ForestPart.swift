import SceneKit
import simd

final class ForestPart: ScenePart {
    static let replaced = ["Fir boughs", "Fir shade"]
    private var forest: Forest?
    private var wet: Float = -1
    private var heard = -1

    override func prepare() {
        forest = Forest(bounds: ForestPlan.bounds, survey: ForestPlan.site)
    }

    override func attach() {
        guard let forest else { return }
        forest.scene = host.scene
        host.scene.rootNode.addChildNode(forest.root)
        for old in host.scene.rootNode.childNodes(passingTest: { node, _ in ForestPart.replaced.contains { node.name?.hasPrefix($0) == true } }) { old.isHidden = true }
    }

    override func reset(_ m: Moment) {
        heard = -1
        forest?.reset()
    }

    override func update(_ m: Moment) {
        guard let forest else { return }
        let damp = Float(min(1, max(m.sky.wetness, m.sky.rain * 2)))
        if abs(damp - wet) > 0.01 { wet = damp; forest.wet(damp) }
        if forest.quality != max(0.35, m.quality) { forest.quality = max(0.35, m.quality) }
        for e in m.news where e.kind == .impact && e.source == .shell && e.gate < 0 && e.section < 0 && e.serial > heard {
            heard = e.serial
            forest.clear(x: e.x, z: e.z, radius: 2.2, time: m.time)
        }
        forest.update(time: m.time, eye: host.eye, size: host.viewport())
    }
}
