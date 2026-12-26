import Foundation
import SceneKit
import simd

struct EyePose: Equatable, Sendable {
    var at: SIMD3<Double>
    var turn: Double
    var tilt: Double
    var angle = 48.0
    var near = 0.2
    var far = 0.0

    var ahead: SIMD3<Double> { SIMD3(-sin(turn) * cos(tilt), sin(tilt), -cos(turn) * cos(tilt)) }

    static func between(_ a: EyePose, _ b: EyePose, _ u: Double) -> EyePose {
        var p = a
        p.at = a.at + (b.at - a.at) * u
        p.turn = a.turn + atan2(sin(b.turn - a.turn), cos(b.turn - a.turn)) * u
        p.tilt = a.tilt + (b.tilt - a.tilt) * u
        p.angle = 2 * atan(tan(a.angle * .pi / 360) * pow(tan(b.angle * .pi / 360) / tan(a.angle * .pi / 360), u)) * 180 / .pi
        p.near = min(a.near, b.near)
        p.far = max(a.far, b.far)
        return p
    }
}

enum EyeHolder: Int, Comparable, Sendable {
    case film, hand, passage, person
    static func < (a: EyeHolder, b: EyeHolder) -> Bool { a.rawValue < b.rawValue }
}

final class EyeDesk {
    private struct Passing {
        var from: EyePose
        var to: () -> EyePose
        var began: Double
        var seconds: Double
    }

    private(set) static weak var live: EyeDesk?
    let eye: SCNNode
    private(set) var pose: EyePose
    private(set) var holder = EyeHolder.film
    private(set) var stray = 0
    var world = (low: SIMD3(-2048.0, -200, -2048), high: SIMD3(2048.0, 900, 2048)) { didSet { write() } }
    var onDissolve: ((Double) -> Void)?
    private var held: Set<EyeHolder> = [.film]
    private var passing: Passing?
    private var clock = 0.0
    private var wrote: simd_float4x4?
    private var tremor = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
    private var breath = 1.0

    init(eye: SCNNode, pose: EyePose) {
        self.eye = eye
        self.pose = pose
        if eye.camera == nil { eye.camera = SCNCamera() }
        EyeDesk.live = self
        write()
    }

    @discardableResult
    func take(_ who: EyeHolder) -> Bool {
        if held.contains(.passage), who == .film { return false }
        held.insert(who)
        holder = held.max() ?? .film
        return holder == who
    }

    func give(_ who: EyeHolder) {
        if who == .passage { passing = nil }
        if who != .film { held.remove(who) }
        holder = held.max() ?? .film
    }

    func set(_ next: EyePose, by who: EyeHolder) {
        guard who == holder, passing == nil, EyeDesk.sound(next) else { return }
        pose = next
        write()
    }

    func glass(_ angle: Double, by who: EyeHolder) {
        var next = pose
        next.angle = angle
        set(next, by: who)
    }

    func colour(tremor turn: simd_quatf, breath share: Double) {
        guard turn.vector.x.isFinite, turn.vector.w.isFinite, share.isFinite, share > 0.5, share < 1.5 else { return }
        tremor = turn
        breath = share
        write()
    }

    var steady: simd_quatf {
        simd_quatf(angle: Float(pose.turn), axis: SIMD3(0, 1, 0)) * simd_quatf(angle: Float(pose.tilt), axis: SIMD3(1, 0, 0))
    }

    func dissolve(_ seconds: Double) { onDissolve?(seconds) }

    func pass(from: EyePose, to: @escaping () -> EyePose, seconds: Double) {
        take(.passage)
        passing = Passing(from: from, to: to, began: clock, seconds: max(0.01, seconds))
    }

    func update(_ time: Double) {
        clock = time
        guard let p = passing else { return }
        let u = min(1, max(0, (time - p.began) / p.seconds)), goal = p.to()
        let next = EyePose.between(p.from, goal, u * u * u * (u * (u * 6 - 15) + 10))
        if EyeDesk.sound(next) {
            pose = u < 1 ? next : goal
            write()
        }
        if u >= 1 { give(.passage) }
    }

    private static func sound(_ p: EyePose) -> Bool {
        let all = [p.at.x, p.at.y, p.at.z, p.turn, p.tilt, p.angle, p.near, p.far]
        return all.allSatisfy(\.isFinite) && p.near >= 0.01 && p.angle > 1 && p.angle < 150
    }

    private func write() {
        if let wrote, !simd_equal(wrote, eye.simdTransform) { stray += 1 }
        eye.simdPosition = SIMD3<Float>(pose.at)
        eye.simdOrientation = steady * tremor
        wrote = eye.simdTransform
        guard let camera = eye.camera else { return }
        let angle = pose.angle * breath
        if abs(camera.fieldOfView - angle) > 1e-4 { camera.fieldOfView = angle }
        if camera.zNear != pose.near { camera.zNear = pose.near }
        let away = simd_max(simd_abs(pose.at - world.low), simd_abs(pose.at - world.high))
        let far = max(pose.far, (simd_length(away) * 1.02 / 64).rounded(.up) * 64)
        if camera.zFar != far { camera.zFar = far }
    }
}
