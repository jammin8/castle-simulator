import QuartzCore
import SceneKit

final class LensPart: ScenePart {
    private(set) static weak var live: LensPart?
    private(set) var lens: Lens?
    private var before = 0.0

    override func prepare() { Lens.prepare() }

    override func attach() {
        lens = Lens(eye: host.eye)
        lens?.settled = CommandLine.arguments.contains { $0.hasPrefix("--views=") }
        LensPart.live = self
    }

    override func reset(_ m: Moment) { lens?.reset() }

    override func update(_ m: Moment) {
        guard let lens else { return }
        let now = CACurrentMediaTime(), dt = min(0.1, max(0, now - before))
        before = now
        lens.guide = DirectorPart.live?.shot.map { Lens.Guide(lens: $0.lens, tempo: $0.tempo, cuts: $0.cut, sharp: $0.sharp, portrait: $0.portrait) }
        lens.frozen = m.paused
        if m.sky.flash > 0.02 { lens.flash(now) }
        lens.rain = Double(m.sky.rain)
        for e in m.news where e.kind == .impact || e.kind == .rockfall {
            lens.shake(at: SIMD3(Float(e.x), Float(e.y), Float(e.z)), power: e.source == .shell ? 0.9 : 0.6, time: now)
        }
        lens.update(focus: m.focus, distance: m.distance, time: now, dt: dt)
    }
}
