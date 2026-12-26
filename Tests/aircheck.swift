import Foundation

@main struct AirCheck {
    static func main() {
        var failed = 0
        func check(_ ok: Bool, _ name: String) { print(ok ? "ok  " : "FAIL", name); if !ok { failed += 1 } }
        func span(_ v: SIMD2<Float>) -> Float { (v * v).sum().squareRoot() }
        let air = Air()
        for _ in 0..<600 { air.update(blow: SIMD2(8, 0), gust: 0.6, dt: 1 / 60) }
        check(abs(air.state.blow.x - 8) < 0.1, "settles to the weather's wind")
        var sum = SIMD2<Float>(), low = Float(99), high = Float(0)
        for i in 0..<4000 {
            let w = air.wind(x: Float(i % 80) * 3 - 120, y: 10, z: Float(i / 80) * 3 - 75)
            sum += w
            low = min(low, span(w)); high = max(high, span(w))
        }
        let mean = sum / 4000
        check(abs(mean.x - 8) < 1.2 && abs(mean.y) < 1.2, "average over the field matches the weather: \(mean)")
        check(low > 0 && high < 18 && high / low > 1.6, "gusts vary but stay sane: \(low) to \(high)")
        check(span(air.wind(x: 5, y: 0.3, z: 5)) < span(air.wind(x: 5, y: 10, z: 5)) * 0.6, "slower near the ground")
        let open = span(air.wind(x: 10, y: 1, z: 0))
        air.ground = { x, _ in abs(x) < 2 ? 9 : 0 }
        check(span(air.wind(x: 10, y: 1, z: 0)) < open * 0.6, "a wall shelters what stands behind it")
        check(span(air.wind(x: -10, y: 1, z: 0)) > open * 0.5, "the windward side is not sheltered")
        let before = air.wind(x: 30, y: 2, z: 30)
        air.update(blow: SIMD2(8, 0), gust: 0.6, dt: 1 / 60)
        check(span(air.wind(x: 30, y: 2, z: 30) - before) < 0.3, "changes smoothly")
        print(failed == 0 ? "air passes" : "FAILED \(failed)")
        exit(failed == 0 ? 0 : 1)
    }
}
