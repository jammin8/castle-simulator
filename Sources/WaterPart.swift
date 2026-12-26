import SceneKit
import simd

final class WaterPart: ScenePart {
    private var made: Water.Made?
    private var water: Water?
    private var heard = -1
    private var turn = 0

    override func prepare() { made = Water.prepare() }

    override func attach() {
        guard let made else { return }
        water = Water(made, scene: host.scene, eye: host.eye)
        self.made = nil
    }

    override func reset(_ m: Moment) {
        heard = -1
        water?.reset()
    }

    override func update(_ m: Moment) {
        guard let water else { return }
        water.quality = Double(m.quality)
        water.update(time: m.time, weather: m.sky, flash: m.sky.flash)
        guard m.dt > 0 else { return }
        for e in m.news where e.kind == .impact && e.serial > heard {
            heard = e.serial
            water.strike(x: e.x, z: e.z, mass: e.source == .shell ? 40 : 1, speed: e.source == .shell ? 25 : 6)
        }
        turn = (turn + 1) % 24
        var left = 12, k = turn
        while k < m.soldiers.count, left > 0 {
            let s = m.soldiers[k]
            k += 24
            let gap = SIMD3(s.x, s.y, s.z) - m.eye
            guard abs(gap.x) < 10, abs(gap.z) < 10, abs(gap.y) < 12, s.speed > 0.15 else { continue }
            water.step(x: Double(s.x), z: Double(s.z), speed: Double(s.speed))
            left -= 1
        }
    }
}
