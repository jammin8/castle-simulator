import Foundation

final class Muster {
    let plan: Nightfall
    let masonry: MasonryLink
    let fire: FireLink
    let beasts: BeastsLink
    let siege: Siege

    init(seed: UInt64, attacker: Bool, difficulty: Int, beginning: Int = 0, history: Nightfall.History = Nightfall.History(), ground: @escaping (Double, Double) -> Double = Site.height, sky: @escaping () -> WeatherState) {
        let ways = Nightfall.Leaning.choices(attacker: attacker)
        plan = Nightfall.night(seed: seed, attacker: attacker, difficulty: difficulty, leaning: ways.indices.contains(beginning) ? ways[beginning] : .open, history: history)
        masonry = MasonryLink(seed: plan.start.seed, ground: ground, sections: plan.start.sections, gates: plan.start.gates)
        fire = FireLink(seed: plan.start.seed)
        beasts = BeastsLink(seed: plan.wild.seed, roster: plan.wild.roster, emberAnger: plan.wild.emberAnger, tideFavour: plan.wild.tideFavour, masonry: masonry, fire: fire)
        siege = Siege(plan.start, modules: [masonry, fire, beasts])
        beasts.wind = { _ in
            let s = sky()
            return (blow: SIMD2(Float(s.wind.x), Float(s.wind.y)), gust: Float(s.gust))
        }
        var lit: [Int: Int] = [:]
        beasts.flame = { [fire] jet, seconds in
            if let id = lit[jet.beast] {
                if seconds <= 0 { fire.endBreath(id) } else if fire.aimBreath(id, from: jet.position, direction: jet.direction) { return }
                lit[jet.beast] = nil
            }
            guard seconds > 0 else { return }
            lit[jet.beast] = fire.breathe(from: jet.position, direction: jet.direction, heat: jet.heat, duration: max(seconds, jet.remaining), reach: jet.reach, spread: jet.halfAngle)
        }
        fire.conditions = { _ in Muster.air(sky()) }
    }

    static func air(_ s: WeatherState) -> FireLink.Conditions {
        FireLink.Conditions(rain: 12 * min(1, max(0, s.rain)), wind: s.wind, gust: s.gust, temperature: s.temperature, damp: s.wetness)
    }
}
