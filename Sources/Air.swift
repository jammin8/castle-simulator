import Foundation

struct AirState: Codable, Equatable {
    var blow = SIMD2<Float>(3, 1)
    var gust: Float = 0
    var phase: Float = 0
    var travel = SIMD2<Float>(0, 0)

    var packed: SIMD4<Float> { SIMD4(blow.x, blow.y, gust, phase) }
}

final class Air {
    static let shared = Air()
    static let wrap: Float = 6283.1853

    private(set) var state = AirState()
    var ground: (Float, Float) -> Float = { _, _ in 0 }

    func restore(_ saved: AirState) { state = saved }

    func update(blow: SIMD2<Float>, gust: Float, dt: Float) {
        guard dt > 0, dt.isFinite, blow.x.isFinite, blow.y.isFinite, gust.isFinite else { return }
        let rate = 1 - exp(-dt / 1.5)
        state.blow += (blow - state.blow) * rate
        state.gust += (min(1, max(0, gust)) - state.gust) * rate
        state.phase = (state.phase + dt).truncatingRemainder(dividingBy: Air.wrap)
        let next = state.travel + state.blow * dt
        state.travel = SIMD2(
            next.x.truncatingRemainder(dividingBy: Air.wrap),
            next.y.truncatingRemainder(dividingBy: Air.wrap))
    }

    static func ripple(_ p: SIMD2<Float>, _ time: Float) -> SIMD2<Float> {
        let a = sin(p.x * 0.08 + 1.7 * sin(p.y * 0.05) + time * 0.2)
        let b = sin(p.y * 0.11 + 1.3 * sin(p.x * 0.07 + 2.1) + time * 0.3)
        let c = sin((p.x + p.y) * 0.31 + time * 0.9)
        return SIMD2(0.5 * a + 0.35 * b + 0.15 * c, 0.6 * b - 0.4 * a * c)
    }

    static func wind(_ s: AirState, x: Float, z: Float, above: Float) -> SIMD2<Float> {
        let r = ripple(SIMD2(x, z) - s.travel, s.phase)
        let lift = log(max(0.05, above) / 0.03 + 1) / log(Float(10) / 0.03 + 1)
        let strength = lift * max(0.05, 1 + (0.22 + 0.6 * s.gust) * r.x)
        let side = SIMD2(-s.blow.y, s.blow.x) * (0.12 + 0.2 * s.gust) * r.y
        return (s.blow + side) * strength
    }

    func wind(x: Float, y: Float, z: Float) -> SIMD2<Float> {
        let base = ground(x, z)
        let open = Air.wind(state, x: x, z: z, above: y - base)
        let speed = (state.blow * state.blow).sum().squareRoot()
        guard speed > 0.1 else { return open }
        let way = state.blow / speed
        var shade: Float = 0
        for reach in [Float(4), 9, 18, 32] {
            let top = ground(x - way.x * reach, z - way.y * reach)
            shade = max(shade, min(1, max(0, (top - y) / (reach * 0.35))) * (1 - reach / 48))
        }
        return open * (1 - 0.8 * shade)
    }

    static let metal = """
    static inline float2 airRipple(float2 p, float time) {
        float a = sin(p.x * 0.08 + 1.7 * sin(p.y * 0.05) + time * 0.2);
        float b = sin(p.y * 0.11 + 1.3 * sin(p.x * 0.07 + 2.1) + time * 0.3);
        float c = sin((p.x + p.y) * 0.31 + time * 0.9);
        return float2(0.5 * a + 0.35 * b + 0.15 * c, 0.6 * b - 0.4 * a * c);
    }
    static inline float2 airWind(float4 state, float2 travel, float2 p, float above) {
        float2 r = airRipple(p - travel, state.w);
        float lift = log(max(0.05, above) / 0.03 + 1.0) / log(10.0 / 0.03 + 1.0);
        float strength = lift * max(0.05, 1.0 + (0.22 + 0.6 * state.z) * r.x);
        float2 side = float2(-state.y, state.x) * (0.12 + 0.2 * state.z) * r.y;
        return (state.xy + side) * strength;
    }
    """
}
