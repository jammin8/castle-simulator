import QuartzCore
import SceneKit

final class DirectorPart: ScenePart {
    private(set) static weak var live: DirectorPart?
    private let crew = Cameraman()
    private var still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var moved = false
    private var asked = false

    var filming: Bool { crew.filming }
    var tempo: Double { still ? 1 : crew.tempo }
    var shot: Cameraman.Shot? { crew.shot }

    override func prepare() {
        let ground = host.ground
        crew.prepare { Double(ground(Float($0), Float($1))) }
    }

    override func attach() { DirectorPart.live = self }

    override func reset(_ m: Moment) {
        crew.reset()
        still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func pose(_ m: Moment, camera: CameraPose) -> CameraPose? {
        asked = true
        let next = crew.film(m.stage, camera: camera, wall: CACurrentMediaTime(), paused: m.paused, notes: m.news.compactMap(DirectorPart.note))
        moved = next != nil
        return next
    }

    func touch() {
        asked = true
        crew.touch()
    }

    override func update(_ m: Moment) {
        if !asked && !m.paused { crew.rest() }
        asked = false
        guard moved, let shot = crew.shot, let desk = EyeDesk.live else {
            moved = false
            return
        }
        moved = false
        var next = desk.pose
        next.angle = shot.lens
        if !still {
            next.turn += shot.sway.yaw
            next.tilt += shot.sway.pitch
        }
        desk.set(next, by: .film)
    }

    private static func note(_ e: Siege.Event) -> Cameraman.Note? {
        switch e.kind {
        case .impact where e.source == .shell: return Cameraman.Note(kind: "boulder", x: e.x, z: e.z, weight: 0.75)
        case .rockfall: return Cameraman.Note(kind: "boulder", x: e.x, z: e.z, weight: 0.9)
        case .captain: return Cameraman.Note(kind: "hero", x: e.x, z: e.z, weight: 0.8)
        default: return nil
        }
    }
}
