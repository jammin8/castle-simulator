import SceneKit

final class DressingPart: ScenePart {
    private var made: Dressing?
    private var castle: SCNNode?
    private var pieces = 0
    private var checked = -10.0
    private var building = false

    private static func count(_ node: SCNNode) -> Int { node.childNodes.reduce(node.childNodes.count) { $0 + $1.childNodes.count } }

    override func prepare() {
        guard let found = Dressing.castle(host.scene.rootNode) else { return }
        let dressing = Dressing()
        dressing.prepare(found)
        (made, castle, pieces) = (dressing, found, DressingPart.count(found))
    }

    override func attach() {
        guard let made else { return }
        host.scene.rootNode.addChildNode(made.node)
    }

    override func reset(_ m: Moment) { made?.reset() }

    override func update(_ m: Moment) {
        if !building, m.wall - checked > 2 || m.wall < checked {
            checked = m.wall
            let found = Dressing.castle(host.scene.rootNode), count = found.map(DressingPart.count) ?? 0
            if let found, found !== castle || count != pieces { renew(found, count) }
        }
        guard let made else { return }
        if made.quality != Double(m.quality) { made.quality = Double(m.quality) }
        made.wetness = 0.25 + 0.75 * min(1, max(0, m.sky.wetness))
        made.follow(m.time)
        made.update(m.time)
    }

    private func renew(_ found: SCNNode, _ count: Int) {
        building = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let fresh = Dressing()
            fresh.prepare(found)
            DispatchQueue.main.async {
                guard let self else { return }
                self.made?.node.removeFromParentNode()
                self.host.scene.rootNode.addChildNode(fresh.node)
                (self.made, self.castle, self.pieces, self.building) = (fresh, found, count, false)
            }
        }
    }
}
