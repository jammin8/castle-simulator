import SceneKit

final class RocksPart: ScenePart {
    private var rocks: Rocks?
    private var waiting: [SIMD3<Double>] = []

    override func prepare() { rocks = Rocks() }

    override func attach() {
        guard let rocks else { return }
        host.scene.rootNode.addChildNode(rocks.root)
    }

    override func reset(_ m: Moment) {
        waiting = []
        rocks?.reset()
    }

    override func update(_ m: Moment) {
        guard let rocks else { return }
        rocks.quality = Double(m.quality)
        for e in m.news where e.kind == .impact || e.kind == .rockfall {
            if e.kind == .impact && e.source != .shell { continue }
            waiting.append(SIMD3(e.x, e.z, e.kind == .rockfall ? 6 : 3.2))
        }
        if waiting.count > 24 { waiting.removeFirst(waiting.count - 24) }
        guard !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        rocks.strike(x: next.x, z: next.y, radius: next.z)
    }
}
