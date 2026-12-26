import Foundation

enum Going {
    enum Ground: UInt8, CaseIterable, Codable, Sendable {
        case cliff, slab, broken, boulders, coarseScree, fineScree, gravel, soil, turf, brush, forest, mud, bog, road, paving, stairs, rubble, timber, shallow, deep, snow
    }

    enum Mover: UInt8, CaseIterable, Codable, Sendable { case man, horse, troll, cart, engine }

    struct Place: Sendable {
        var ground: Ground
        var rise: Float = 0
        var cross: Float = 0
        var wet: Float = 0
        var depth: Float = 0
        var flow: Float = 0
        var growth: Float = 0
        var width: Float = 1000
        var height: Float = 100
    }

    struct Body: Sendable {
        var mover: Mover = .man
        var pack: Float = 6
        var armour: Float = 13
        var tired: Float = 0
        var climb: Float = 1
        var light: Float = 1
        var drive: Float = 0.45
        var climber = false
        var tall: Float = 1.75
    }

    struct Step: Sendable, Equatable {
        var speed: Float = 0
        var effort: Float = 0
        var slip: Float = 0
        var hurt: Float = 0
        var slide: Float = 0
        var hands: UInt8 = 0
        var abreast: Int32 = 0
        var order: Float = 0
        var noise: Float = 0
        var dust: Float = 0
        var track: Float = 0
        var back: Float = 0
        var passable: Bool { speed > 0 }
    }

    struct Trait: Sendable {
        var pace: Float
        var paceWet: Float
        var cost: Float
        var costWet: Float
        var grip: Float
        var gripWet: Float
        var feet: Float
        var hands: Float
        var loose: Float
        var repose: Float
        var rough: Float
        var order: Float
        var noise: Float
        var dust: Float
        var soft: Float
        var horse: Float
        var troll: Float
        var roll: Float
        var rollWet: Float
    }

    static let list: [Trait] = [
        Trait(pace: 0.35, paceWet: 0.30, cost: 2.4, costWet: 2.6, grip: 0.65, gripWet: 0.45, feet: 0.70, hands: 1.2, loose: 0, repose: 9, rough: 1.00, order: 0.02, noise: 44, dust: 0, soft: 0, horse: 0, troll: 0.9, roll: 9, rollWet: 9),
        Trait(pace: 0.92, paceWet: 0.85, cost: 1.1, costWet: 1.15, grip: 0.65, gripWet: 0.48, feet: 0.72, hands: 1.2, loose: 0, repose: 9, rough: 0.28, order: 0.60, noise: 44, dust: 0.05, soft: 0, horse: 0.20, troll: 0.6, roll: 0.05, rollWet: 0.05),
        Trait(pace: 0.72, paceWet: 0.66, cost: 1.9, costWet: 2.0, grip: 0.63, gripWet: 0.50, feet: 0.70, hands: 1.7, loose: 0.05, repose: 1.2, rough: 0.75, order: 0.15, noise: 50, dust: 0.1, soft: 0, horse: 0.12, troll: 0.75, roll: 9, rollWet: 9),
        Trait(pace: 0.45, paceWet: 0.38, cost: 2.5, costWet: 2.7, grip: 0.62, gripWet: 0.42, feet: 0.60, hands: 1.1, loose: 0, repose: 1.0, rough: 1.00, order: 0.05, noise: 46, dust: 0, soft: 0, horse: 0, troll: 0.6, roll: 9, rollWet: 9),
        Trait(pace: 0.58, paceWet: 0.56, cost: 2.2, costWet: 2.2, grip: 0.60, gripWet: 0.52, feet: 0.66, hands: 0.80, loose: 0.35, repose: 0.78, rough: 0.85, order: 0.12, noise: 63, dust: 0.15, soft: 0.1, horse: 0, troll: 0.5, roll: 9, rollWet: 9),
        Trait(pace: 0.72, paceWet: 0.74, cost: 2.1, costWet: 1.9, grip: 0.58, gripWet: 0.55, feet: 0.64, hands: 0.74, loose: 0.55, repose: 0.70, rough: 0.45, order: 0.25, noise: 63, dust: 0.5, soft: 0.6, horse: 0.30, troll: 0.4, roll: 0.25, rollWet: 0.25),
        Trait(pace: 0.90, paceWet: 0.90, cost: 1.18, costWet: 1.18, grip: 0.58, gripWet: 0.53, feet: 0.55, hands: 0.70, loose: 0.30, repose: 0.65, rough: 0.25, order: 0.80, noise: 64, dust: 0.4, soft: 0.25, horse: 0.40, troll: 0.5, roll: 0.10, rollWet: 0.11),
        Trait(pace: 0.96, paceWet: 0.84, cost: 1.12, costWet: 1.45, grip: 0.60, gripWet: 0.38, feet: 0.62, hands: 0.90, loose: 0.08, repose: 0.8, rough: 0.18, order: 0.90, noise: 40, dust: 1.0, soft: 0.6, horse: 0.47, troll: 0.55, roll: 0.065, rollWet: 0.16),
        Trait(pace: 0.94, paceWet: 0.90, cost: 1.20, costWet: 1.30, grip: 0.65, gripWet: 0.45, feet: 0.66, hands: 1.0, loose: 0, repose: 1.0, rough: 0.22, order: 0.92, noise: 33, dust: 0.15, soft: 0.3, horse: 0.47, troll: 0.55, roll: 0.13, rollWet: 0.20),
        Trait(pace: 0.80, paceWet: 0.77, cost: 1.40, costWet: 1.50, grip: 0.63, gripWet: 0.47, feet: 0.70, hands: 1.1, loose: 0, repose: 1.1, rough: 0.50, order: 0.40, noise: 50, dust: 0.1, soft: 0.25, horse: 0.35, troll: 0.6, roll: 0.20, rollWet: 0.25),
        Trait(pace: 0.84, paceWet: 0.79, cost: 1.30, costWet: 1.40, grip: 0.62, gripWet: 0.45, feet: 0.66, hands: 1.0, loose: 0.08, repose: 1.0, rough: 0.45, order: 0.35, noise: 54, dust: 0.1, soft: 0.45, horse: 0.40, troll: 0.5, roll: 0.16, rollWet: 0.24),
        Trait(pace: 0.72, paceWet: 0.60, cost: 1.7, costWet: 2.4, grip: 0.38, gripWet: 0.28, feet: 0.35, hands: 0.55, loose: 0.15, repose: 0.4, rough: 0.30, order: 0.55, noise: 46, dust: 0, soft: 1.0, horse: 0.22, troll: 0.22, roll: 0.20, rollWet: 0.30),
        Trait(pace: 0.56, paceWet: 0.48, cost: 1.9, costWet: 2.4, grip: 0.42, gripWet: 0.34, feet: 0.35, hands: 0.5, loose: 0.10, repose: 0.4, rough: 0.55, order: 0.20, noise: 46, dust: 0, soft: 1.0, horse: 0, troll: 0, roll: 9, rollWet: 9),
        Trait(pace: 1.00, paceWet: 0.96, cost: 1.05, costWet: 1.12, grip: 0.62, gripWet: 0.50, feet: 0.62, hands: 0.8, loose: 0.05, repose: 0.8, rough: 0.08, order: 1.00, noise: 48, dust: 0.8, soft: 0.3, horse: 0.47, troll: 0.55, roll: 0.045, rollWet: 0.07),
        Trait(pace: 1.00, paceWet: 0.98, cost: 1.0, costWet: 1.0, grip: 0.62, gripWet: 0.46, feet: 0.62, hands: 0.8, loose: 0, repose: 9, rough: 0.08, order: 1.00, noise: 44, dust: 0.1, soft: 0, horse: 0.30, troll: 0.5, roll: 0.03, rollWet: 0.03),
        Trait(pace: 1.00, paceWet: 0.93, cost: 1.0, costWet: 1.0, grip: 0.62, gripWet: 0.46, feet: 1.0, hands: 1.7, loose: 0, repose: 9, rough: 0.25, order: 0.60, noise: 45, dust: 0.1, soft: 0, horse: 0.35, troll: 0.6, roll: 9, rollWet: 9),
        Trait(pace: 0.60, paceWet: 0.55, cost: 2.1, costWet: 2.2, grip: 0.60, gripWet: 0.48, feet: 0.62, hands: 1.0, loose: 0.25, repose: 0.78, rough: 0.85, order: 0.15, noise: 62, dust: 0.7, soft: 0.1, horse: 0, troll: 0.55, roll: 9, rollWet: 9),
        Trait(pace: 0.97, paceWet: 0.88, cost: 1.0, costWet: 1.0, grip: 0.52, gripWet: 0.34, feet: 0.45, hands: 0.8, loose: 0, repose: 9, rough: 0.12, order: 0.90, noise: 53, dust: 0.05, soft: 0, horse: 0.20, troll: 0, roll: 0.03, rollWet: 0.03),
        Trait(pace: 0.78, paceWet: 0.78, cost: 1.5, costWet: 1.5, grip: 0.40, gripWet: 0.40, feet: 0.45, hands: 0.8, loose: 0.10, repose: 0.6, rough: 0.55, order: 0.40, noise: 56, dust: 0, soft: 0.1, horse: 0.25, troll: 0.4, roll: 0.13, rollWet: 0.13),
        Trait(pace: 0.75, paceWet: 0.75, cost: 1.6, costWet: 1.6, grip: 0.40, gripWet: 0.40, feet: 0.35, hands: 0.6, loose: 0.10, repose: 0.6, rough: 0.60, order: 0.20, noise: 54, dust: 0, soft: 0, horse: 0.20, troll: 0.35, roll: 9, rollWet: 9),
        Trait(pace: 0.92, paceWet: 0.85, cost: 1.3, costWet: 1.4, grip: 0.40, gripWet: 0.30, feet: 0.60, hands: 1.0, loose: 0.20, repose: 0.8, rough: 0.30, order: 0.60, noise: 55, dust: 0, soft: 1.0, horse: 0.35, troll: 0.45, roll: 0.15, rollWet: 0.22),
    ]

    static let traits: UnsafePointer<Trait> = {
        let p = UnsafeMutablePointer<Trait>.allocate(capacity: list.count)
        p.initialize(from: list, count: list.count)
        return UnsafePointer(p)
    }()

    static let weight: Float = 75
    static let bins = 257
    static let edge: Float = 1.6

    static let curves: UnsafePointer<Float> = {
        let shape: [(a: Double, b: Double, c: Double, d: Double, e: Double, k: Double)] = [
            (-3.3717, 25.8255, 92.6594, -0.1624, 0.0019, 1), (-2.8292, 20.9482, 77.6346, 0.2228, -0.0004, 1),
            (-2.2893, 19.4024, 65.3577, 0.6226, -0.0020, 1), (-2.171, 10.064, 63.66, 0.628, -0.00463, 0.9),
        ]
        let all = shape.flatMap { s in (0..<bins).map { i -> Float in
            let tilt = atan(Double(i) / Double(bins - 1) * 2 * Double(edge) - Double(edge)), deg = tilt * 180 / .pi, u = (deg - s.a) / s.b
            return Float(max(0.05, s.k * (s.c / (.pi * s.b * (1 + u * u)) + s.d + s.e * deg)) * cos(tilt))
        } }
        let p = UnsafeMutablePointer<Float>.allocate(capacity: all.count)
        p.initialize(from: all, count: all.count)
        return UnsafePointer(p)
    }()

    static func base(_ rise: Float, _ drive: Float) -> Float {
        let b = (min(edge, max(-edge, rise)) + edge) / (2 * edge) * Float(bins - 1), i = min(bins - 2, Int(b)), u = b - Float(i)
        let d = min(2.999, max(0, drive)), k = Int(d), v = d - Float(k)
        let p = curves + k * bins + i
        return (p[0] * (1 - u) + p[1] * u) * (1 - v) + (p[bins] * (1 - u) + p[bins + 1] * u) * v
    }

    static func burden(_ body: Body) -> Float { body.pack + body.armour * 1.25 }

    static func haul(_ load: Float, _ rise: Float) -> Float {
        let flat = max(0.3, 1.095 - 0.0026 * load - 0.000058 * load * load), steep = min(1.3, 97.7 / (weight + load)), w = min(1, max(0, rise) * 2.5)
        return flat * (1 - w) + steep * w
    }

    static func held(_ rise: Float, _ t: Trait) -> Float {
        guard rise > 0, t.loose > 0 else { return 1 }
        return 1 - t.loose * (0.25 + 0.75 * min(1, rise / t.repose)) * min(1, rise * 6.7)
    }

    static func sight(_ light: Float, _ rough: Float) -> Float {
        let dark = 1 - min(1, max(0, light)), blind = max(0, 1 - max(0, light) * 16.7)
        return (1 - (0.17 + 0.42 * rough) * dark * (0.55 + 0.45 * dark)) * (1 - 0.40 * blind)
    }

    static func wade(_ depth: Float) -> Float {
        if depth <= 0.2 { return 1 - 1.67 * max(0, depth) }
        return 0.467 * pow(depth, -0.22) * (1 - 0.3 * min(1, max(0, (depth - 0.9) / 0.4)))
    }

    static func sink(_ depth: Float) -> Float { depth <= 0 ? 1 : max(0.08, 1 - 3.01 * min(0.55, depth) + 2.34 * min(0.55, depth) * min(0.55, depth)) }

    static func mix(_ dry: Float, _ soaked: Float, _ wet: Float) -> Float { dry + (soaked - dry) * min(1, max(0, wet)) }

    static func need(_ rise: Float, _ cross: Float) -> Float { 0.18 + 0.77 * (rise * rise + cross * cross).squareRoot() }

    static func care(_ grip: Float, _ want: Float) -> Float { max(0.4, 1 - 2 * max(0, 0.62 - grip) * min(1, max(0, (want - grip + 0.22) * 2.5))) }

    static func limits(_ place: Place, _ body: Body) -> (feet: Float, hands: Float) {
        let t = traits[Int(place.ground.rawValue)], hold = mix(t.grip, t.gripWet, place.wet) / t.grip, bulk = 1 - min(0.3, burden(body) / 150)
        let hands: Float = place.ground == .cliff ? (body.climber ? 8 : 0) : t.hands
        return (t.feet * (0.35 + 0.65 * hold), hands * (0.4 + 0.6 * hold) * bulk)
    }

    static func open(_ p: Place, _ b: Body) -> Bool {
        let t = traits[Int(p.ground.rawValue)], steep = (p.rise * p.rise + p.cross * p.cross).squareRoot(), water = p.ground == .shallow || p.ground == .deep
        let hold = mix(t.grip, t.gripWet, p.wet) / t.grip
        switch b.mover {
        case .man:
            let l = limits(p, b)
            guard steep <= max(l.feet, l.hands), p.width >= 0.4, p.height >= 0.26 * b.tall, p.growth < 0.98 else { return false }
            if water { return p.depth <= (b.armour > 8 ? 1.05 : 1.2) && p.depth * p.flow <= (b.armour > 8 ? 0.8 : 0.9) }
            return p.ground == .bog ? p.depth <= 0.56 : p.depth <= 1
        case .horse:
            guard t.horse > 0, steep <= t.horse * (0.5 + 0.5 * hold), p.width >= 1.2, p.height >= 2.1, p.growth < 0.7 else { return false }
            return water ? p.depth <= 1.3 && p.depth * p.flow <= 1.4 : p.ground == .snow ? p.depth <= 0.41 : p.depth <= 0.3
        case .troll:
            guard t.troll > 0, steep <= t.troll * (0.6 + 0.4 * hold), p.width >= 3, p.height >= 3.8 else { return false }
            return p.depth <= (water ? 2.6 : 1.2)
        case .cart:
            let drag = mix(t.roll, t.rollWet, p.wet) + 0.5 * p.depth
            return p.width >= 2.2 && drag + 2 * p.rise <= 0.40 && drag < 0.34 && p.rise > -0.25 && abs(p.cross) < 0.16 && p.growth < 0.35 && p.depth < 0.75
        case .engine:
            let drag = 1.6 * mix(t.roll, t.rollWet, p.wet) + 0.5 * p.depth
            return p.width >= 3.4 && drag + p.rise <= 0.17 * b.climb && p.rise > -0.12 * b.climb && abs(p.cross) < 0.09 && p.growth < 0.2 && p.depth < 0.4
        }
    }

    static func pace(_ p: Place, _ b: Body = Body()) -> Float {
        guard open(p, b) else { return 0 }
        let t = traits[Int(p.ground.rawValue)], wet = min(1, max(0, p.wet)), surface = mix(t.pace, t.paceWet, wet), water = p.ground == .shallow || p.ground == .deep
        let steep = (p.rise * p.rise + p.cross * p.cross).squareRoot()
        switch b.mover {
        case .man:
            let load = burden(b), l = limits(p, b), eager = 1 - 0.3 * max(0, min(3, b.drive) - 1) * t.rough
            var v: Float
            if p.ground == .stairs, abs(p.rise) > 0.3 {
                v = (p.rise > 0 ? (0.30 + 0.11 * p.rise) / p.rise : max(0.3, 1.24 + 0.81 * p.rise)) * (0.82 + 0.3 * min(3, max(0, b.drive))) * haul(load, p.rise) * surface
            } else {
                let want = need(p.rise, p.cross)
                v = base(p.rise, b.drive) * surface * haul(load, p.rise) * held(p.rise, t) * care(mix(t.grip, t.gripWet, wet), want) * eager
                if p.ground == .fineScree, p.rise < -0.35, b.light > 0.3 { v = max(v, v + (0.9 + 0.25 * min(2, b.drive) - v) * min(1, (-0.35 - p.rise) * 8)) }
            }
            v *= (1 - 0.44 * min(1, abs(p.cross) * 0.85)) * sight(b.light, min(1, t.rough + 0.35 * p.growth)) * (1 - 0.80 * min(1, p.growth)) * (1 - 0.30 * b.tired)
            v *= 1 + (b.climb - 1) * min(1, abs(p.rise) * 3)
            if water { v *= wade(p.depth) } else if p.depth > 0.01 { v *= sink(p.depth) }
            if p.width < 0.65 { v *= 0.55 }
            v *= stoop(p.height * 1.75 / b.tall)
            if p.ground == .cliff, b.climber { return max(0.004, min(v, 0.05 * b.climb / max(0.3, steep) * sight(b.light, 0.8))) }
            if steep > l.feet {
                let over = min(1, (steep - l.feet) / max(0.05, l.hands - l.feet)), turn = min(1, (steep - l.feet) * 7)
                v += (min(v, (0.16 - 0.08 * over) * b.climb * (1 - 0.3 * b.tired) * sight(b.light, 0.8) * (0.8 + 0.2 * min(2, b.drive))) - v) * turn
            }
            return max(0.02, v)
        case .horse:
            var v = 1.6 * (0.35 + 0.65 * surface) * sight(min(1, b.light * 1.6 + 0.12), t.rough * 0.8) * (1 - 0.85 * p.growth) * (1 - 0.3 * b.tired) * held(p.rise, t)
            v *= 1 + max(0, b.drive - 1) * 1.15 * (1 - t.rough) * max(0, 1 - steep * 2.4)
            v = min(v, p.rise > 0.01 ? 0.19 / p.rise : p.rise < -0.04 ? 0.17 / -p.rise : 99)
            if p.ground == .stairs { v = min(v, 0.6) }
            if p.depth > 0.02 { v *= max(0.25, 1 - (water ? 0.55 : 1.8) * p.depth) }
            return max(0.08, v)
        case .troll:
            let firm = 1 - t.soft * (0.10 + 0.30 * wet)
            var v = 2.0 * firm * (1 - 0.35 * t.rough) * (1 - 0.25 * p.growth) * max(0.35, 1 - 0.3 * p.depth) * (1 - 0.3 * b.tired) * held(p.rise, t)
            v *= 0.88 + 0.27 * min(2, max(0, b.drive)) * max(0, 1 - 2 * steep)
            v = min(v, p.rise > 0.01 ? 0.17 / p.rise : p.rise < -0.05 ? 0.28 / -p.rise : 99)
            return max(0.1, v * sight(min(1, b.light + 0.25), t.rough * 0.5))
        case .cart:
            let pull = mix(t.roll, t.rollWet, wet) + 0.5 * p.depth + 2 * max(0, p.rise)
            return max(0.08, min(1.05, 0.125 / max(0.03, pull)) * (p.rise < 0 ? max(0.35, 1 + p.rise * 3) : 1) * (1 - 0.3 * b.tired) * sight(b.light, 0.4) * (1 - p.growth))
        case .engine:
            let pull = 1.6 * mix(t.roll, t.rollWet, wet) + 0.5 * p.depth + max(0, p.rise)
            return max(0.03, 0.5 * min(1, 0.06 * b.climb / max(0.02, pull)) * (p.rise < 0 ? max(0.3, 1 + p.rise * 6) : 1) * (1 - 0.3 * b.tired) * sight(b.light, 0.4))
        }
    }

    struct Chart: Sendable {
        let body: Body
        let wet: Float
        let speeds: [Float]
        let own: Float
        static let across = 17
        static let along = 97

        init(_ body: Body, wet: Float = 0) {
            self.body = body
            self.wet = wet
            own = Going.own(body)
            speeds = Ground.allCases.flatMap { g in (0..<Chart.across).flatMap { c in (0..<Chart.along).map { r in
                Going.pace(Place(ground: g, rise: Float(r) * 0.025 - 1.2, cross: Float(c) * 0.075, wet: wet, depth: g == .deep ? 0.6 : g == .shallow ? 0.15 : g == .snow ? 0.05 : 0), body)
            } } }
        }

        func pace(_ ground: Ground, _ rise: Float, _ cross: Float = 0, growth: Float = 0) -> Float {
            let x = min(95.999, max(0, (rise + 1.2) * 40)), y = min(15.999, abs(cross) * 13.3333), i = Int(x), j = Int(y), u = x - Float(i), v = y - Float(j)
            let at = (Int(ground.rawValue) * Chart.across + j) * Chart.along + i
            return speeds.withUnsafeBufferPointer { p in
                let a = p[at], b = p[at + 1], c = p[at + Chart.along], d = p[at + Chart.along + 1]
                guard min(min(a, b), min(c, d)) > 0 else { return Going.pace(Place(ground: ground, rise: rise, cross: cross, wet: wet, growth: growth), body) }
                return growth >= 0.98 ? 0 : ((a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v) * (1 - 0.8 * growth)
            }
        }
    }

    static func own(_ b: Body) -> Float {
        switch b.mover {
        case .man: return base(0, b.drive) * haul(burden(b), 0) * (1 - 0.30 * b.tired)
        case .horse: return 1.6 * (1 - 0.3 * b.tired) * (1 + max(0, b.drive - 1) * 1.058)
        case .troll: return 1.86 * (1 - 0.3 * b.tired) * (0.88 + 0.27 * min(2, max(0, b.drive)))
        case .cart: return 1.05 * (1 - 0.3 * b.tired)
        case .engine: return 0.417 * (1 - 0.3 * b.tired)
        }
    }

    static func share(_ p: Place, _ b: Body = Body()) -> Float { pace(p, b) / own(b) }

    static func power(_ speed: Float, _ rise: Float, _ cost: Float, _ load: Float) -> Float {
        let s = max(0.001, speed * (1 + rise * rise).squareRoot()), g = min(130, max(-60, rise * 100)), ratio = load / weight
        let grade = 0.34 * s * g * (1 - pow(1.05, 1 - pow(1.1, g + 32)))
        return 1.25 + (0.19 + cost * (1.78 * pow(s, 0.58) + 0.27 * s * s * s * s) + grade) * (1 + 1.96 * pow(ratio, 1.36))
    }

    static func step(_ p: Place, _ b: Body = Body()) -> Step {
        let v = pace(p, b)
        guard v > 0 else { return Step() }
        let t = traits[Int(p.ground.rawValue)], wet = min(1, max(0, p.wet)), steep = (p.rise * p.rise + p.cross * p.cross).squareRoot(), have = mix(t.grip, t.gripWet, wet)
        let dry = max(0, 1 - wet * 5), water = p.ground == .shallow || p.ground == .deep, down = p.rise < -0.05
        var s = Step()
        s.speed = v
        switch b.mover {
        case .man:
            let load = burden(b), l = limits(p, b), scramble = steep > l.feet, margin = have - (p.ground == .stairs ? 0.30 : need(p.rise, p.cross))
            s.back = 1 - held(p.rise, t)
            var cost = mix(t.cost, t.costWet, wet) + 0.9 * p.growth
            if p.ground == .snow { cost = 1.3 + 8.2 * min(0.6, p.depth) } else if p.depth > 0.05 { cost += 2.4 * min(1, p.depth) }
            s.effort = power(v / max(0.3, 1 - s.back), p.rise, cost, load) + (scramble ? 1.5 : 0)
            if scramble { s.hands = p.ground == .cliff || steep > (l.feet + l.hands) * 0.5 ? 2 : 1 }
            let quick = 0.75 + 0.25 * min(2.5, v / 1.15), dark = 1 - min(1, b.light)
            let skid = 1 / (1 + exp(1.17 + 14.09 * (margin + (scramble ? 0.30 : 0.15)))) * 0.5, trip = 0.0009 * t.rough * (1 + 5 * dark * dark)
            let swept: Float = water ? 0.02 * min(1, max(0, (p.depth * p.flow - 0.35) / 0.5)) : 0
            s.slip = min(1, ((skid + trip) * quick * (down ? 1.5 : 1) + swept) * (1 + 0.6 * b.tired) * (1 + load / 90) / max(0.6, b.climb))
            let rub = have * 0.72
            s.slide = steep > rub ? min(60, 1.5 + (steep - rub) * 55) : min(4, v * v / (19.6 * max(0.05, rub - steep * 0.9)))
            s.hurt = min(1, 0.04 * ((0.015 + 0.06 * t.rough) * (down ? 2.4 : 1) + (steep > rub ? 0.08 + min(0.6, max(0, steep - 0.5)) : 0) + (scramble ? 0.2 : 0)))
            s.order = max(0, min(1, t.order * (1 - min(0.85, steep * 1.1)) * (1 - 0.7 * p.growth) * (scramble ? 0.1 : 1) * (0.55 + 0.45 * sight(b.light, 0.5))))
            s.abreast = Int32(max(1, min(400, p.width / (0.72 + 1.3 * (1 - s.order)))))
            s.noise = t.noise + 18 * log10(max(0.2, v / 1.15)) + min(7, b.armour * 0.3) + 6 * p.growth + (p.ground == .forest || p.ground == .brush ? -9 * wet : p.ground == .mud || p.ground == .soil ? 5 * wet : 0)
            s.dust = t.dust * dry * min(4, v * v * 0.76)
            s.track = min(1, t.soft * (0.35 + 0.65 * (p.depth > 0 ? 1 : wet)) * (1 + load / 150))
        case .horse:
            s.effort = 0.8 + 1.7 * v * (mix(t.cost, t.costWet, wet)) + 32 * v * max(0, p.rise)
            s.slip = min(1, 0.25 / (1 + exp(1.17 + 14.09 * (have * 0.9 + 0.1 - 0.18 - 0.77 * steep))) + 0.0006 * t.rough)
            s.hurt = 0.02 + 0.08 * steep
            s.slide = steep > have * 0.6 ? 8 : 1
            s.order = t.order * max(0, 1 - 3.5 * steep) * (1 - p.growth)
            s.abreast = Int32(max(1, min(200, p.width / (1.4 + 2 * (1 - s.order)))))
            s.noise = t.noise + 12 + 16 * log10(max(0.3, v / 1.6))
            s.dust = min(6, 2.2 * t.dust * dry * v / 1.6)
            s.track = min(1, t.soft * (0.6 + 0.4 * wet) * 1.6)
        case .troll:
            s.effort = 0.4 + 0.8 * v * t.cost + 30 * v * max(0, p.rise)
            s.slip = min(1, 0.12 / (1 + exp(1.17 + 14.09 * (have - 0.03 - 0.77 * steep))) + 0.0002 * t.rough)
            s.hurt = 0.03 + 0.06 * steep
            s.slide = steep > have * 0.65 ? 15 : 2
            s.hands = steep > t.troll * 0.7 ? 2 : 0
            s.abreast = Int32(max(1, min(20, p.width / 6)))
            s.noise = t.noise + 28
            s.dust = min(8, 5 * t.dust * dry)
            s.track = min(1, 0.15 + t.soft * 2)
        case .cart, .engine:
            let heavy: Float = b.mover == .engine ? 2 : 1
            s.effort = 3 + 40 * v * (mix(t.roll, t.rollWet, wet) + max(0, p.rise)) * heavy
            s.slip = 0.0003 + 0.004 * max(0, abs(p.cross) - 0.06)
            s.hurt = 0.2
            s.abreast = Int32(max(1, min(20, p.width / (2.2 * heavy + 1))))
            s.noise = t.noise + 18 + 4 * heavy
            s.dust = min(6, 2 * heavy * t.dust * dry)
            s.track = min(1, t.soft * (0.7 + 0.3 * wet) * 2 * heavy)
        }
        return s
    }

    static func stoop(_ height: Float) -> Float {
        height >= 1.85 ? 1 : height >= 1.2 ? 0.76 + 0.24 * (height - 1.2) / 0.65 : height >= 0.9 ? 0.38 + 0.38 * (height - 0.9) / 0.3 : 0.24 + 0.14 * max(0, height - 0.6) / 0.3
    }

    static func through(_ width: Float, _ speed: Float) -> Float {
        let file = speed / (0.36 + 1.06 * max(0.05, speed))
        return width < 1.2 ? file : max(file, 1.3 * (width - 0.3) * min(1, speed / 0.9))
    }

    static func tire(_ effort: Float, _ seconds: Float, climb: Float = 1) -> Float {
        let ratio = effort / (7.5 * climb)
        return ratio > 1 ? seconds * (ratio - 1) / 650 : -seconds * (1 - ratio) / 500
    }

    static func heard(_ noise: Float, people: Int = 1, ambient: Float) -> Float {
        let d = pow(10, (noise + 10 * log10(Float(max(1, people))) - ambient + 10) / 20)
        return d / (1 + d / 150)
    }
}
