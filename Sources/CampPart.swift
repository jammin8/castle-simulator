import SceneKit

final class CampPart: ScenePart {
    private var camp: Encampment?
    private var last = 0.0
    private var looked = 0.0

    override func prepare() { camp = Encampment(ground: host.ground, stocked: false) }

    override func attach() { camp?.attach(to: host.scene.rootNode) }

    override func reset(_ m: Moment) {
        camp?.reset()
        last = 0
        looked = 0
    }

    override func update(_ m: Moment) {
        guard let camp, m.time.isFinite else { return }
        if m.time < last - 0.5 { reset(m) }
        last = m.time
        camp.view = CampView(node: host.eye, size: host.viewport())
        camp.rain = m.sky.rain
        camp.wetness = m.sky.wetness
        camp.state.windX = m.sky.wind.x
        camp.state.windZ = m.sky.wind.y
        for e in m.news where e.kind == .impact && e.source == .shell {
            camp.hit(x: e.x, z: e.z, radius: 2.4, power: 1.1, fire: false, time: m.time)
        }
        if m.time - looked >= 0.5 {
            looked = m.time
            visit(m.stage.figures, camp.state)
        }
        camp.update(time: m.time)
    }

    private func visit(_ figures: [Stage.Figure], _ state: CampState) {
        for owner in [CampOwner.attacker, .defender] { state.recall(owner, x: 0, z: 0, radius: 1000) }
        for f in figures where f.shown && f.onWall == nil && !f.routed && !f.fighting {
            let owner = f.attacker ? CampOwner.attacker : .defender, men = Double(f.strength)
            if f.speed < 0.6 || f.job == .burn {
                _ = state.raid(x: f.x, z: f.z, radius: 4, men: men * 0.3, by: owner)
            } else {
                _ = state.raid(x: f.x, z: f.z, radius: 1.5, men: men * 0.2, by: owner, task: .wreck)
            }
        }
    }
}
