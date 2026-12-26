import SceneKit

final class SightPart: ScenePart {
    private var wall = 0.0

    override func prepare() {
        let ground = host.ground
        Sight.shared.prepare { Double(ground(Float($0), Float($1))) }
    }

    override func attach() {
        let ground = host.ground
        Sight.shared.on = true
        EscaladePart.remembered = { (Sight.shared.trace(ladder: $0)?.fade ?? 0) * Sight.ladderFade > 3 }
        ScenePart.gaze = { siege, sky, open in
            Sight.shared.look(siege, sky: sky, open: open) { Double(ground(Float($0), Float($1))) }
        }
    }

    override func reset(_ m: Moment) { Sight.shared.begin(m.siege) }

    override func update(_ m: Moment) {
        if !m.paused { Sight.shared.advance(min(0.1, max(0, m.wall - wall))) }
        wall = m.wall
    }
}
