import Foundation

struct CameraPose: Equatable {
    var x: Double
    var z: Double
    var rise: Double
    var angle: Double
    var pitch: Double
    var distance: Double

    var eye: SIMD3<Double> {
        SIMD3(
            x + sin(angle) * cos(pitch) * distance,
            rise + sin(pitch) * distance,
            z + cos(angle) * cos(pitch) * distance)
    }
}

final class Flight {
    enum Key: Hashable { case forward, back, left, right, up, down }

    private(set) var held = Set<UInt16>()
    private var velocity = SIMD3<Double>()
    private var reach = 0.0
    private var lift = 0.0
    private var ease = 1.0
    var fast = false

    var active: Bool { !held.isEmpty || abs(velocity.x) + abs(velocity.y) + abs(velocity.z) + lift > 0.01 }

    @discardableResult
    func press(_ code: UInt16) -> Bool {
        guard Keys.flight[code] != nil else { return false }
        held.insert(code)
        return true
    }

    @discardableResult
    func release(_ code: UInt16) -> Bool {
        held.remove(code)
        return Keys.flight[code] != nil
    }

    func stop() {
        held.removeAll()
        velocity = .zero
        reach = 0
        lift = 0
        ease = 1
        fast = false
    }

    func update(_ pose: CameraPose, dt: Double, floor: ((Double, Double) -> Double)? = nil) -> CameraPose {
        guard dt > 0 else { return pose }
        if reach <= 0 { reach = pose.distance }
        reach *= pow(max(0.1, pose.distance) / reach, 1 - exp(-dt / 0.8))
        let down = Set(held.compactMap { Keys.flight[$0] })
        func axis(_ plus: Key, _ minus: Key) -> Double {
            (down.contains(plus) ? 1 : 0) - (down.contains(minus) ? 1 : 0)
        }
        var wish = SIMD3(axis(.right, .left), axis(.up, .down), axis(.forward, .back))
        let size = (wish * wish).sum().squareRoot()
        if size > 1 { wish /= size }
        let pace = min(70, max(5, reach * 0.75)) * (fast ? 2.8 : 1)
        let rate = 1 - exp(-dt / (size > 0 ? 0.14 : 0.2))
        let before = velocity
        velocity += (wish * pace - velocity) * rate
        if size == 0, (velocity * velocity).sum() < 0.0004 { velocity = .zero }
        let mean = (before + velocity) * 0.5, eye = pose.eye
        var drift = SIMD2(cos(pose.angle) * mean.x - sin(pose.angle) * mean.z, -sin(pose.angle) * mean.x - cos(pose.angle) * mean.z)
        func brake(_ v: Double, _ at: Double, _ low: Double, _ high: Double) -> Double {
            v > 0 ? min(v, max(0, high - at) * 2.5) : max(v, -max(0, at - low) * 2.5)
        }
        drift.x = brake(drift.x, eye.x, Site.west - 40, Site.east + 40)
        drift.y = brake(drift.y, eye.z, Site.north - 40, Site.south + 40)
        var climb = 0.0
        if let floor {
            let speed = (drift * drift).sum().squareRoot(), far = min(110, speed * 0.7), count = max(3, Int(far / 1.6))
            if speed > 0.05 {
                for i in 0...count {
                    let ahead = far * Double(i) / Double(count), t = ahead / speed
                    let need = floor(eye.x + drift.x * t, eye.z + drift.y * t) + 0.7 - eye.y - mean.y * t
                    climb = max(climb, need / max(t, 0.12))
                }
            }
        }
        let wanted = 45 / max(climb, 45)
        ease += (wanted - ease) * (1 - exp(-dt / (wanted < ease ? 0.08 : 0.4)))
        drift *= ease
        lift += (climb - lift) * (1 - exp(-dt / (climb > lift ? 0.05 : 0.14)))
        if climb == 0, lift < 0.01 { lift = 0 }
        let up = mean.y + min(lift, 60)
        var next = pose
        next.x += drift.x * dt
        next.z += drift.y * dt
        next.rise += up > 0 ? min(up * dt, max(0, 170 - eye.y)) : up * dt
        return Flight.bound(next)
    }

    func look(_ pose: CameraPose, dx: Double, dy: Double) -> CameraPose {
        let eye = pose.eye
        var next = pose
        next.angle -= dx * 0.0045
        next.pitch = min(1.5, max(-0.7, pose.pitch + dy * 0.0045))
        next.x = eye.x - sin(next.angle) * cos(next.pitch) * next.distance
        next.z = eye.z - cos(next.angle) * cos(next.pitch) * next.distance
        next.rise = eye.y - sin(next.pitch) * next.distance
        return Flight.bound(next)
    }

    static func bound(_ pose: CameraPose) -> CameraPose {
        var next = pose
        next.distance = min(500, max(2.5, pose.distance))
        let eye = next.eye
        next.x += min(Site.east + 40, max(Site.west - 40, eye.x)) - eye.x
        next.z += min(Site.south + 40, max(Site.north - 40, eye.z)) - eye.z
        next.rise += min(490, max(-40, eye.y)) - eye.y
        return next
    }

    static func settle(_ pose: CameraPose, ground: (Double, Double) -> Double, floor: (Double, Double) -> Double) -> CameraPose {
        var next = bound(pose)
        var eye = next.eye
        let low = floor(eye.x, eye.z)
        if eye.y < low {
            next.rise += low - eye.y
            eye.y = low
        }
        let ray = SIMD3(-sin(next.angle) * cos(next.pitch), -sin(next.pitch), -cos(next.angle) * cos(next.pitch))
        var reach = 2.5
        var hit: Double?
        while reach < 500 {
            let at = eye + ray * reach
            if at.y <= ground(at.x, at.z) {
                var near = max(2.5, reach - 1.5), far = reach
                for _ in 0..<8 {
                    let mid = (near + far) / 2, p = eye + ray * mid
                    if p.y <= ground(p.x, p.z) { far = mid } else { near = mid }
                }
                hit = far
                break
            }
            reach += 1.5
        }
        next.distance = hit ?? min(80, max(20, next.distance))
        next.x = eye.x + ray.x * next.distance
        next.z = eye.z + ray.z * next.distance
        next.rise = eye.y + ray.y * next.distance
        return next
    }
}
