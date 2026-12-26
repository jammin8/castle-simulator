import Foundation

@main struct FlightCheck {
    static func main() {
        var failed = 0
        func check(_ ok: Bool, _ name: String) { print(ok ? "ok  " : "FAIL", name); if !ok { failed += 1 } }
        let start = CameraPose(x: 0, z: 0, rise: 2, angle: 0, pitch: 0.5, distance: 40)
        func fly(_ codes: [UInt16], from: CameraPose = start, seconds: Double = 1, hz: Double = 60, fast: Bool = false) -> CameraPose {
            let f = Flight()
            f.fast = fast
            codes.forEach { f.press($0) }
            var p = from
            for _ in 0..<Int((seconds * hz).rounded()) { p = f.update(p, dt: 1 / hz) }
            return p
        }
        let w = fly([13])
        check(w.z < -15 && abs(w.x) < 1e-9, "W goes the way the camera looks")
        check(fly([2]).x > 15, "D goes right")
        check(fly([14]).rise > 15, "E rises")
        var west = start
        west.angle = .pi / 2
        check(fly([13], from: west).x < -15, "W follows the heading")
        check(fly([13], fast: true).z < w.z * 2, "Shift is faster")
        check(abs(fly([13], hz: 120).z - w.z) < 0.4 && abs(fly([13], hz: 30).z - w.z) < 0.8, "same speed at 30, 60 and 120 frames a second")
        let diagonal = fly([13, 2])
        check(abs(hypot(diagonal.x, diagonal.z) + w.z) < 0.1, "diagonal is no faster")
        check(fly([13, 1]).z == 0, "opposite keys cancel")
        let f = Flight()
        f.press(13)
        var p = start
        for _ in 0..<60 { p = f.update(p, dt: 1 / 60) }
        f.release(13)
        let let0 = p.z
        for _ in 0..<120 { p = f.update(p, dt: 1 / 60) }
        check(!f.active && let0 - p.z < 8, "glides to a stop")
        let looked = Flight().look(start, dx: 200, dy: -160)
        let a = start.eye, b = looked.eye
        check(((a - b) * (a - b)).sum() < 1e-12 && looked.pitch < 0, "looking round keeps the eye still and can look up")
        check(abs(fly([13], seconds: 30).eye.z - Site.north + 40) < 1e-6, "stays over the battlefield")
        let hill: (Double, Double) -> Double = { x, z in max(0, 30 - hypot(x, z + 60) * 0.8) }
        let set = Flight.settle(start, ground: hill) { hill($0, $1) + 1.5 }
        let e = set.eye - start.eye
        check((e * e).sum() < 1e-9 && abs(set.rise - hill(set.x, set.z)) < 0.05, "turning point sits on the ground without moving the eye")
        var low = start
        var clear = 99.0
        let g = Flight()
        g.press(13)
        low.pitch = 0.05
        for _ in 0..<600 {
            low = Flight.settle(g.update(low, dt: 1 / 60), ground: hill) { hill($0, $1) + 1.5 }
            clear = min(clear, low.eye.y - hill(low.eye.x, low.eye.z))
        }
        check(clear > 1.49, "flies over a hill instead of through it")
        print(failed == 0 ? "flight passes" : "FAILED \(failed)")
        exit(failed == 0 ? 0 : 1)
    }
}
