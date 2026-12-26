import Foundation

final class BeastsLink: SiegeClock, SiegeStriker, SiegeBooster, SiegeHerald {
    typealias Vec = SIMD3<Double>
    typealias Spot = Site.Spot

    struct News: Codable, Equatable {
        var time: Double
        var attacker: Bool
        var urgent: Bool
        var beast: Int
        var x: Double
        var z: Double
        var words: String
    }

    struct Harm: Equatable {
        var engine: Int
        var share: Double
        var at: Vec
        var direction: Vec
        var momentum: Double
    }

    private struct State: Codable, Equatable {
        var ticks = 0
        var begun = false
        var dice: Siege.Dice
        var air = AirState()
        var bodies: [Beasts.Body] = []
        var engines: [Beasts.Engine] = []
        var fires: [Beasts.Flame] = []
        var power = [Double](repeating: 1, count: 2 * Siege.half)
        var aura = [Double](repeating: 1, count: 2 * Siege.half)
        var dread = [Double](repeating: 0, count: 2 * Siege.half)
        var quiver = [Double](repeating: BeastsLink.quiver, count: 2 * Siege.half)
        var ready = [Double](repeating: 0, count: 2 * Siege.half)
        var bolts: [Int: Double] = [:]
        var asked: [Int: Double] = [:]
        var think = [0.0, 0.0]
        var lamp = 0.0
        var news: [News] = []
    }

    private struct Save: Codable {
        var beasts: Data
        var state: State
    }

    static let men = Double(Siege.companySize)
    static let quiver = 10.0
    static let refill = 1.0 / 45
    static let volley = 9.0
    static let bolt = 14.0
    static let netting = 22.0
    static let lampEvery = 100.0
    static let lampLight = 25.0
    static let wizard = 2
    static let gateEnergy = 315_000.0
    static let stoneEnergy = 1_140_000.0
    static let engineEnergy = 90_000.0
    static let fear = 0.24
    static let heart = 0.12
    static let shock = 0.0016
    static let dawn = 150.0
    static let memory = 32
    static let jetHeat = 3000.0

    let beasts: Beasts
    weak var masonry: SiegeMasonry?
    weak var fire: SiegeFire?
    var wind: ((Siege) -> (blow: SIMD2<Float>, gust: Float))?
    var harm: ((Siege, Harm) -> Void)?
    var flame: ((Beasts.Jet, Double) -> Void)?
    private let seed: UInt64
    private let anger: Double
    private let favour: Double
    private let breeze = Air()
    private var state: State
    private var field = Beasts.Field()
    private var strikes: [Siege.Hit] = []
    private var signs: [Siege.Event] = []
    private var log: [Beasts.Event] = []
    private var film: [(time: Double, poses: [Beasts.Pose])] = []

    init(seed: UInt64 = 1, roster: [Beasts.Entry] = Beasts.roster, emberAnger: Double = 0, tideFavour: Double = 0, masonry: SiegeMasonry? = nil, fire: SiegeFire? = nil) {
        self.seed = seed
        anger = emberAnger
        favour = tideFavour
        self.masonry = masonry
        self.fire = fire
        beasts = Beasts(seed: seed, roster: roster)
        state = State(dice: Siege.Dice(seed: seed, stream: 83))
    }

    private init(_ o: BeastsLink) {
        seed = o.seed
        anger = o.anger
        favour = o.favour
        beasts = o.beasts.twin()
        state = o.state
        field = o.field
        strikes = o.strikes
        signs = o.signs
        log = o.log
        film = o.film
        wind = o.wind
    }

    func twin() -> SiegeModule { BeastsLink(self) }

    func restart() {
        beasts.restart()
        state = State(dice: Siege.Dice(seed: seed, stream: 83))
        clear()
    }

    func save() -> Data? {
        guard let data = beasts.save() else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(Save(beasts: data, state: state))
    }

    func resume(_ data: Data) {
        guard let saved = try? JSONDecoder().decode(Save.self, from: data), saved.state.power.count == 2 * Siege.half else { restart(); return }
        beasts.resume(saved.beasts)
        state = saved.state
        clear()
    }

    private func clear() {
        field = Beasts.Field()
        strikes = []
        signs = []
        log = []
        film = []
    }

    func poses(at time: Double) -> [Beasts.Pose] {
        guard let last = film.last else { return beasts.poses }
        if time >= last.time { return last.poses }
        guard let next = film.firstIndex(where: { $0.time >= time }), next > 0 else { return film[0].poses }
        let a = film[next - 1], b = film[next], t = (time - a.time) / max(1e-9, b.time - a.time)
        return zip(a.poses, b.poses).map { BeastsLink.blend($0, $1, t) }
    }

    static func blend(_ a: Beasts.Pose, _ b: Beasts.Pose, _ t: Double) -> Beasts.Pose {
        guard a.visible, b.visible, a.act != .away else { return t < 0.5 ? a : b }
        func mix(_ u: Double, _ v: Double) -> Double { u + (v - u) * t }
        func arc(_ u: Double, _ v: Double) -> Double { u + atan2(sin(v - u), cos(v - u)) * t }
        func loop(_ u: Double, _ v: Double) -> Double { let s = u + (v < u ? v + 1 - u : v - u) * t; return s >= 1 ? s - 1 : s }
        var p = t < 0.5 ? a : b
        p.actTime = a.act == b.act ? mix(a.actTime, b.actTime) : p.actTime
        p.position = a.position + (b.position - a.position) * t
        p.velocity = a.velocity + (b.velocity - a.velocity) * t
        let near = (a.orientation * b.orientation).sum() < 0 ? b.orientation * -1 : b.orientation
        let q = a.orientation + (near - a.orientation) * t
        p.orientation = q / max(1e-9, (q * q).sum().squareRoot())
        p.yaw = arc(a.yaw, b.yaw)
        p.pitch = mix(a.pitch, b.pitch)
        p.bank = arc(a.bank, b.bank)
        p.wingPhase = loop(a.wingPhase, b.wingPhase)
        p.gaitPhase = loop(a.gaitPhase, b.gaitPhase)
        p.wingLoad = mix(a.wingLoad, b.wingLoad)
        p.wingSpread = mix(a.wingSpread, b.wingSpread)
        p.flapStrength = mix(a.flapStrength, b.flapStrength)
        p.gaitSpeed = mix(a.gaitSpeed, b.gaitSpeed)
        p.headYaw = mix(a.headYaw, b.headYaw)
        p.headPitch = mix(a.headPitch, b.headPitch)
        p.jaw = mix(a.jaw, b.jaw)
        p.breath = mix(a.breath, b.breath)
        p.ground = mix(a.ground, b.ground)
        p.touch = mix(a.touch, b.touch)
        p.net = mix(a.net, b.net)
        p.alight = mix(a.alight, b.alight)
        p.petrify = mix(a.petrify, b.petrify)
        p.strikeAge = b.strikeAge < a.strikeAge ? p.strikeAge : mix(a.strikeAge, b.strikeAge)
        if let u = a.aim, let v = b.aim, ((u - v) * (u - v)).sum() < 9 { p.aim = u + (v - u) * t }
        return p
    }

    var jets: [Beasts.Jet] { beasts.jets }
    var washes: [Beasts.Wash] { beasts.washes }
    var news: [News] { state.news }
    var trolls: [Int: Double] { beasts.pushes.reduce(into: [:]) { $0[$1.engine, default: 0] += 1 } }
    var air: AirState { state.air }

    func dread(_ unit: Int) -> Double { state.dread.indices.contains(unit) ? state.dread[unit] : 0 }

    func drain() -> [Beasts.Event] {
        let out = log
        log.removeAll(keepingCapacity: true)
        return out
    }

    @discardableResult
    func ask(_ beast: Int, _ aim: Beasts.Aim, attacker: Bool, _ siege: Siege) -> Int? {
        guard beasts.creatures.indices.contains(beast) else { return nil }
        let c = beasts.creatures[beast], side: Beasts.Side = attacker ? .ember : .tide
        let wings = siege.night.wings.filter { $0.attacker == attacker && $0.captain != nil }
        let from = wings.map { ($0, center($0.id, siege)) }.min { reach($0.1, c) < reach($1.1, c) }
        guard let from, let id = from.0.captain else { return nil }
        let captain = siege.night.captains[id]
        state.asked[beast] = siege.clock
        return beasts.ask(beast, aim, by: side, envoy: Beasts.Envoy(name: captain.name, skill: 0.35 + 0.5 * captain.steadiness, x: from.1.x, z: from.1.z))
    }

    private func reach(_ s: Spot, _ c: Beasts.Creature) -> Double { hypot(s.x - c.position.x, s.z - c.position.z) }

    private func center(_ wing: Int, _ siege: Siege) -> Spot {
        let all = siege.night.companies.filter { $0.wing == wing && siege.units[$0.id].hp > 0 }
        guard !all.isEmpty else { return wing < 4 ? Spot(0, 78) : Spot(0, -78) }
        return Spot(all.reduce(0) { $0 + siege.units[$1.id].x } / Double(all.count), all.reduce(0) { $0 + siege.units[$1.id].z } / Double(all.count))
    }

    func advance(_ siege: Siege) {
        if !state.begun { begin(siege) }
        state.ticks += 1
        if state.ticks % 60 == 1 { weather(siege) }
        if state.ticks % 6 == 1 { gather(siege) }
        sky(siege)
        field.bodies = state.bodies
        field.engines = state.engines
        field.fires = state.fires
        field.gates = siege.night.gates
        field.breaches = Siege.sections.filter { siege.night.sections[$0.id] <= 0 }.map(\.at)
        let now = state.air
        field.flow = { [relief = beasts.relief] p in
            let w = Air.wind(now, x: Float(p.x), z: Float(p.z), above: Float(max(0.5, p.y - relief.ground(p.x, p.z))))
            return SIMD2(Double(w.x), Double(w.y))
        }
        let lit = flame == nil ? [] : beasts.jets
        beasts.step(field)
        field.flow = nil
        if let flame, !lit.isEmpty {
            let still = beasts.jets
            for j in lit where !still.contains(where: { $0.beast == j.beast }) { flame(j, 0) }
        }
        resolve(siege)
        breathe(siege)
        if state.ticks % 30 == 7 { answer(siege) }
        if state.ticks % 60 == 13 { feel(siege) }
        for army in 0..<2 where siege.clock >= state.think[army] { captains(army == 0, siege) }
        if film.count >= BeastsLink.memory { film.removeFirst() }
        film.append((siege.clock, beasts.poses))
    }

    private func begin(_ siege: Siege) {
        state.begun = true
        state.think = [20 + 10 * state.dice.next(), 20 + 10 * state.dice.next()]
        let air = wind?(siege) ?? (blow: blow(siege), gust: Float(siege.night.storm))
        state.air = AirState(blow: air.blow, gust: air.gust)
        if anger > 0 { beasts.wood(.felled(by: .ember, share: anger)) }
        if favour > 0 { beasts.wood(.addressed(by: .tide, skill: favour)) }
    }

    private func blow(_ siege: Siege) -> SIMD2<Float> {
        let speed = 3 + 8 * siege.night.storm
        return SIMD2(Float(sin(siege.night.wind) * speed), Float(cos(siege.night.wind) * speed))
    }

    private func weather(_ siege: Siege) {
        let air = wind?(siege) ?? (blow: blow(siege), gust: Float(siege.night.storm))
        breeze.restore(state.air)
        breeze.update(blow: air.blow, gust: air.gust, dt: 1)
        state.air = breeze.state
        guard let fire else { return }
        if state.ticks % 300 == 1, fire.heat(Beasts.oldWood) > 0.3 {
            let near = siege.units.filter { $0.hp > 0 }.min { hypot($0.x - Beasts.oldWood.x, $0.z - Beasts.oldWood.z) < hypot($1.x - Beasts.oldWood.x, $1.z - Beasts.oldWood.z) }
            if let near { beasts.wood(.burned(by: near.attacker ? .ember : .tide, share: 0.08)) }
        }
    }

    private func sky(_ siege: Siege) {
        let storm = min(1, max(0, siege.night.storm)), left = siege.tuning.length - siege.clock
        let light = min(1, max(0, 1 - left / BeastsLink.dawn))
        field.wind = Vec(Double(state.air.blow.x), 0, Double(state.air.blow.y))
        field.gust = Double(state.air.gust)
        field.storm = storm
        field.rain = min(1, max(0, storm - 0.4) / 0.6)
        field.dark = 0.75 * (1 - light)
        field.sun = max(0, light - 0.4) * (1 - 0.6 * storm)
        field.night = min(1, siege.clock / siege.tuning.length)
    }

    private func gather(_ siege: Siege) {
        state.bodies.removeAll(keepingCapacity: true)
        for u in siege.units where u.hp > 0 {
            let c = siege.night.companies[u.id]
            guard !c.gone else { continue }
            var cover = [0.45, 0.1, 0.2][u.kind] + 0.35 * c.dug, up = 0.0
            if let p = c.perch { cover += 0.25; up = Site.walls[p].height }
            if c.inside != nil { cover = 0.92 }
            state.bodies.append(Beasts.Body(id: u.id, ember: u.attacker, x: u.x, z: u.z, men: u.hp * BeastsLink.men, up: up, radius: 6, cover: min(0.95, cover),
                                            spears: c.routed ? 0 : [0.55, 0.1, 0.25][u.kind], bows: u.kind == 1 && !c.routed ? 1 : 0, spread: 0.7 * (1 - c.cohesion)))
        }
        state.engines = siege.night.engines.filter { $0.health > 0 }.map { Beasts.Engine(id: $0.id, ember: $0.attacker, x: $0.at.x, z: $0.at.z, mass: 2600, height: 4, shoots: true) }
        state.fires = siege.night.places.filter { $0.fire > 0.05 }.map { Beasts.Flame(x: Site.buildings[$0.id].at.x, z: Site.buildings[$0.id].at.z, radius: Site.buildings[$0.id].width * 0.5, heat: 3 * $0.fire) }
        if let fire {
            state.fires = Site.buildings.compactMap { b in
                let h = fire.burning(building: b.id)
                return h > 0.05 ? Beasts.Flame(x: b.at.x, z: b.at.z, radius: b.width * 0.5, heat: 3 * h) : nil
            }
        }
    }

    private func resolve(_ siege: Siege) {
        for e in beasts.drain() {
            if e.kind == .refused || e.kind == .driven { state.asked[e.beast] = siege.clock + 60 }
            let c = beasts.creatures[e.beast], ember = c.side == .ember || c.side == .wild && beasts.state.wood.foe == .tide
            log.append(e)
            switch e.kind {
            case .scatter, .scorch, .snatch:
                guard case .body(let id)? = e.target else { break }
                strikes.append(Siege.Hit(source: e.kind == .scorch ? .fire : .machine, attacker: ember, unit: nil, target: .unit(id), amount: max(0, e.men) / BeastsLink.men, shock: e.shock))
            case .gateHit:
                guard case .gate(let g)? = e.target else { break }
                knock(.gate(g), e, ember, siege)
            case .wallHit:
                if let s = section(e) { knock(.section(s), e, ember, siege) }
            case .stoneLands:
                if case .wall? = e.target, let s = section(e) { knock(.section(s), e, ember, siege) }
                signs.append(Siege.Event(kind: .impact, source: .machine, side: ember, x: e.position.x, y: e.position.y, z: e.position.z, amount: min(1, e.energy / 50_000)))
            case .engineHit:
                guard case .engine(let k)? = e.target else { break }
                harm?(siege, Harm(engine: k, share: e.energy / BeastsLink.engineEnergy, at: e.position, direction: e.direction, momentum: e.momentum))
            case .crash:
                if e.mass > 1000 { signs.append(Siege.Event(kind: .impact, source: .fall, side: ember, x: e.position.x, y: e.position.y, z: e.position.z, amount: min(1, e.energy / 500_000))) }
            default: break
            }
            tell(e, c, siege)
        }
        if log.count > 4096 { log.removeFirst(log.count - 4096) }
    }

    private func section(_ e: Beasts.Event) -> Int? {
        guard case .wall(let w)? = e.target else { return nil }
        let best = Siege.sections.filter { $0.wall == w }.min { hypot($0.at.x - e.position.x, $0.at.z - e.position.z) < hypot($1.at.x - e.position.x, $1.at.z - e.position.z) }
        return best.flatMap { hypot($0.at.x - e.position.x, $0.at.z - e.position.z) < 12 ? $0.id : nil }
    }

    private func knock(_ target: Siege.Hit.Target, _ e: Beasts.Event, _ ember: Bool, _ siege: Siege) {
        guard ember else { return }
        if let masonry {
            let to: Siege.Blow.Target
            switch target {
            case .gate(let g): to = .gate(g)
            case .section(let s): to = .section(s)
            case .unit: return
            }
            masonry.strike(Siege.Blow(target: to, source: .machine, at: Spot(e.position.x, e.position.z), y: e.position.y, mass: e.mass, speed: max(0.1, e.speed), damage: 0), siege)
            return
        }
        let scale: Double
        if case .gate = target { scale = BeastsLink.gateEnergy } else { scale = BeastsLink.stoneEnergy }
        strikes.append(Siege.Hit(source: .machine, attacker: true, unit: nil, target: target, amount: e.energy / scale))
    }

    private func tell(_ e: Beasts.Event, _ c: Beasts.Creature, _ siege: Siege) {
        let name = c.name, owner = c.side == .ember
        func say(_ attacker: Bool, _ urgent: Bool, _ words: String) {
            state.news.append(News(time: siege.clock, attacker: attacker, urgent: urgent, beast: c.id, x: e.position.x, z: e.position.z, words: words))
            if state.news.count > 60 { state.news.removeFirst() }
        }
        let what = ["The dragon", "A Hollow Herald", "A great eagle", "A troll", "A tree warden"][c.kind.rawValue]
        switch e.kind {
        case .omen where c.kind == .dragon: for side in [true, false] { say(side, true, "Something vast is flying in from the north-west.") }
        case .arrival where c.kind != .warden: say(owner, false, "\(name) has come.")
        case .roused: for side in [true, false] { say(side, true, "The Old Wood is walking.") }
        case .refused where c.side != .wild: say(owner, false, "\(name) refuses\(e.reason.map { BeastsLink.why($0) } ?? "").")
        case .driven: for side in [true, false] { say(side, false, "\(what) is driven off.") }
        case .killed: for side in [true, false] { say(side, true, "\(what) is dead.") }
        case .panic: say(owner, true, "\(name) has bolted.")
        case .left where c.side != .wild && c.act == .gone: say(owner, false, "\(name) has left us.")
        default: break
        }
    }

    private static func why(_ r: Beasts.Reason) -> String {
        switch r {
        case .tired: return ": too tired"
        case .hurt: return ": hurt"
        case .afraid: return ": afraid"
        case .danger: return ": too many bows there"
        case .weather: return ": not in this weather"
        case .sunlight: return ": the sun is coming"
        case .pestered: return ": asked too often"
        case .cannot: return ": it cannot be done"
        default: return ""
        }
    }

    private func breathe(_ siege: Siege) {
        if let flame {
            if state.ticks % 12 == 0 { for j in beasts.jets { flame(j, 0.2) } }
            return
        }
        guard let fire else { return }
        for j in beasts.jets {
            var p = j.position, gone = 0.0
            while gone < j.reach, p.y > beasts.relief.top(p.x, p.z) { p += j.direction; gone += 1 }
            guard gone < j.reach else { continue }
            let at = Spot(p.x, p.z), share = 1 - 0.6 * gone / j.reach
            let house = Site.buildings.first { b in
                let dx = at.x - b.at.x, dz = at.z - b.at.z, c = cos(b.heading), s = sin(b.heading)
                return abs(dx * c - dz * s) < b.width / 2 + 1 && abs(dx * s + dz * c) < b.depth / 2 + 1
            }
            fire.ignite(at, heat: BeastsLink.jetHeat * share, building: house?.id, siege)
        }
    }

    private func answer(_ siege: Siege) {
        let now = siege.clock
        for u in siege.units {
            state.quiver[u.id] = min(BeastsLink.quiver, state.quiver[u.id] + 0.5 * BeastsLink.refill)
            let c = siege.night.companies[u.id]
            guard u.hp > 0, !c.routed, !c.gone, state.ready[u.id] <= now, u.kind != 0 else { continue }
            if u.kind == 1, u.ammo == 0 || state.quiver[u.id] < 1 { continue }
            let up = c.perch.map { Site.walls[$0].height } ?? 0, eye = Vec(u.x, beasts.relief.ground(u.x, u.z) + up + 1.7, u.z)
            let range = u.kind == 1 ? 75.0 : 20
            guard let b = beasts.nearest(to: eye, hostileTo: u.attacker, within: range) else { continue }
            let skill = 0.5 * c.people.bows * (0.6 + 0.4 * c.morale) * (1 - 0.3 * u.fatigue), count = max(1, Int(u.hp * BeastsLink.men * (u.kind == 1 ? 0.5 : 0.04)))
            let kind: Beasts.Missile = u.kind == 2 ? .net : beasts.creatures[b].kind == .warden ? .fireArrow : .arrow
            guard let odds = beasts.odds(kind, from: eye, at: b, skill: skill), odds.chance > 0.004 else { continue }
            guard beasts.loose(kind, from: eye, count: count, at: b, skill: skill) != nil else { continue }
            state.ready[u.id] = now + (u.kind == 1 ? BeastsLink.volley : BeastsLink.netting) * (1 + 0.3 * u.fatigue)
            if u.kind == 1 { state.quiver[u.id] -= 1 }
        }
        for e in siege.night.engines where e.health > 0 && e.route.isEmpty && (state.bolts[e.id] ?? 0) <= now {
            let at = Vec(e.at.x, beasts.relief.ground(e.at.x, e.at.z) + 2.5, e.at.z)
            guard siege.units.contains(where: { $0.attacker == e.attacker && $0.hp > 0 && !siege.night.companies[$0.id].routed && hypot($0.x - e.at.x, $0.z - e.at.z) < 45 }),
                  let b = beasts.nearest(to: at, hostileTo: e.attacker, within: 150), let odds = beasts.odds(.bolt, from: at, at: b), odds.chance > 0.03 else { continue }
            if beasts.loose(.bolt, from: at, count: 1, at: b) != nil { state.bolts[e.id] = now + BeastsLink.bolt }
        }
        lamp(siege)
    }

    private func lamp(_ siege: Siege) {
        let now = siege.clock
        guard now >= state.lamp, siege.night.captains.indices.contains(BeastsLink.wizard), siege.night.captains[BeastsLink.wizard].alive else { return }
        let captain = siege.night.captains[BeastsLink.wizard], at = center(captain.wing, siege)
        let eye = Vec(at.x, beasts.relief.top(at.x, at.z) + 6, at.z)
        guard let b = beasts.nearest(to: eye, hostileTo: false, within: 80), beasts.creatures[b].kind == .herald || beasts.creatures[b].kind == .dragon else { return }
        beasts.kindle(x: eye.x, y: eye.y, z: eye.z, radius: 80, power: 0.7, seconds: BeastsLink.lampLight)
        state.lamp = now + BeastsLink.lampEvery
    }

    private func feel(_ siege: Siege) {
        for u in siege.units {
            guard u.hp > 0 else { state.power[u.id] = 1; state.aura[u.id] = 1; state.dread[u.id] = 0; continue }
            let c = siege.night.companies[u.id]
            var m = beasts.mood(x: u.x, z: u.z, up: c.perch.map { Site.walls[$0].height } ?? 0, ember: u.attacker)
            if c.inside != nil { m *= 0.4 }
            let calm = siege.night.wings[c.wing].captain.map { siege.night.captains[$0].steadiness } ?? 0.3
            let was = state.dread[u.id], next = was + (m - was) * 0.35
            state.dread[u.id] = next
            state.power[u.id] = 1 - BeastsLink.fear * max(0, next) * (1 - 0.4 * calm)
            state.aura[u.id] = 1 + BeastsLink.heart * max(0, -next)
            if next > 0.15 { strikes.append(Siege.Hit(source: .officer, attacker: !u.attacker, unit: nil, target: .unit(u.id), amount: 0, shock: BeastsLink.shock * next * (1 - 0.5 * calm))) }
        }
    }

    private func captains(_ attacker: Bool, _ siege: Siege) {
        let army = attacker ? 0 : 1, now = siege.clock, wings = siege.night.wings.filter { $0.attacker == attacker && !$0.spent }
        let keen = wings.compactMap(\.captain).map { siege.night.captains[$0].initiative }.max() ?? 0.3
        state.think[army] = now + 14 - 6 * keen + 4 * state.dice.next()
        let foes = siege.night.contacts[army].filter { now - $0.seenAt < 60 }
        let side: Beasts.Side = attacker ? .ember : .tide
        let free = beasts.creatures.filter { c in
            guard c.fit, !c.leaving, c.act != .panic, c.act != .downed, c.aim == nil, c.fear < 0.35, c.fatigue < 0.45 else { return false }
            guard c.side == side || c.side == .wild && beasts.state.wood.foe != nil && beasts.state.wood.foe != side else { return false }
            guard now - (state.asked[c.id] ?? -99) > (c.kind.flies ? 70 : 45) else { return false }
            return !beasts.state.petitions.contains { $0.beast == c.id && $0.progress == .sent }
        }
        guard !free.isEmpty else { return }
        for c in free.prefix(2) { if let aim = wish(c, attacker, foes, siege) { ask(c.id, aim, attacker: attacker, siege) } }
    }

    private func crowd(_ foes: [Siege.Contact], _ near: Spot, _ within: Double, _ siege: Siege) -> Spot? {
        var best = 0.0, out: Spot?
        for f in foes where hypot(f.x - near.x, f.z - near.z) < within {
            let mass = foes.reduce(0.0) { $0 + $1.strength * max(0, 1 - hypot($1.x - f.x, $1.z - f.z) / 25) }
            let friends = siege.units.filter { $0.attacker != (siege.units[f.id].attacker) && $0.hp > 0 && hypot($0.x - f.x, $0.z - f.z) < 7 }.count
            let worth = mass / (1 + 0.5 * Double(friends)) - hypot(f.x - near.x, f.z - near.z) / within * 0.6 + (f.perched ? 0.2 : 0)
            if worth > best { best = worth; out = Spot(f.x, f.z) }
        }
        return out
    }

    private func wish(_ c: Beasts.Creature, _ attacker: Bool, _ foes: [Siege.Contact], _ siege: Siege) -> Beasts.Aim? {
        let here = Spot(c.position.x, c.position.z), roll = state.dice.next()
        let rivals = beasts.creatures.filter { $0.fit && $0.kind.flies && $0.act.airborne && ($0.side == .ember) != attacker && $0.side != .wild }
        let engines = siege.night.engines.filter { $0.attacker != attacker && $0.health > 0 }
        switch c.kind {
        case .dragon:
            if roll < 0.2, harm != nil, let e = engines.randomPick(state.dice.next()) { return .tear(engine: e.id) }
            return crowd(foes, here, 260, siege).map { c.breath > 0.4 ? .burn($0) : .harass($0) }
        case .herald:
            if roll < 0.3, let r = rivals.first { return .hunt(r.id) }
            if let s = crowd(foes, here, 260, siege) { return roll > 0.85 ? .snatch(s) : .harass(s) }
            return .scout(Site.zones[Int(state.dice.next() * 8)].at)
        case .eagle:
            if roll < 0.55, let r = rivals.min(by: { $0.kind.rawValue > $1.kind.rawValue }) { return .hunt(r.id) }
            if roll > 0.7, harm != nil, let e = engines.randomPick(state.dice.next()) { return .tear(engine: e.id) }
            if roll < 0.25 { return .scout(Site.zones[Int(state.dice.next() * 8)].at) }
            if let s = crowd(foes, Spot(0, 0), 200, siege) { return .harass(s) }
            return .protect(Spot(0, -20))
        case .troll:
            let aims = siege.night.wings.filter { $0.attacker && !$0.spent && [.assault, .probe].contains($0.intent.posture) }.compactMap { w -> Int? in
                if case .gate(let g) = w.intent.aim, siege.night.gates[g] > 0, Site.gates[g].ring == .outer { return g }
                return nil
            }
            if let g = aims.min(by: { hypot(Site.gates[$0].at.x - here.x, Site.gates[$0].at.z - here.z) < hypot(Site.gates[$1].at.x - here.x, Site.gates[$1].at.z - here.z) }), roll < 0.6 { return .batter(gate: g) }
            if let e = siege.night.engines.first(where: { $0.attacker && $0.health > 0 && !$0.route.isEmpty }), let to = e.route.first { return .push(engine: e.id, to: Site.zones[to].at) }
            if let s = crowd(foes, here, 150, siege) { return roll < 0.8 ? .hurl(s) : .march(s) }
            return nil
        case .warden:
            if harm != nil, roll < 0.4, let e = engines.min(by: { hypot($0.at.x - here.x, $0.at.z - here.z) < hypot($1.at.x - here.x, $1.at.z - here.z) }) { return .tear(engine: e.id) }
            return crowd(foes, here, 220, siege).map { .march($0) }
        }
    }

    func hits(_ siege: Siege) -> [Siege.Hit] {
        let out = strikes
        strikes.removeAll(keepingCapacity: true)
        return out
    }

    func events(_ siege: Siege) -> [Siege.Event] {
        let out = signs
        signs.removeAll(keepingCapacity: true)
        return out
    }

    func boost(_ unit: Siege.Unit) -> Siege.Boost {
        guard state.power.indices.contains(unit.id) else { return Siege.Boost() }
        return Siege.Boost(aura: state.aura[unit.id], power: state.power[unit.id], shelter: 1)
    }
}

private extension Array {
    func randomPick(_ roll: Double) -> Element? { isEmpty ? nil : self[Swift.min(count - 1, Int(roll * Double(count)))] }
}
