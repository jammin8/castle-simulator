import SceneKit

final class OutworksPart: ScenePart {
    private var works: Outworks?

    override func prepare() {
        let made = makeOutworks()
        made.warm()
        works = made
    }

    override func attach() {
        guard let works else { return }
        host.scene.rootNode.addChildNode(works)
        FlameField.shared.adopt(works)
    }

    override func reset(_ m: Moment) {
        works?.reset()
        update(m)
    }

    override func update(_ m: Moment) {
        guard let works else { return }
        works.quality = Double(m.quality)
        works.damp = 0.25 + 0.75 * m.sky.wetness
        for p in m.stage.places { works.follow(building: p.id, holder: p.holder, loopholes: p.loopholes, fire: p.fire, standing: p.standing) }
        works.update(time: m.time, wind: SIMD2(Float(m.sky.wind.x), Float(m.sky.wind.y)))
    }
}
