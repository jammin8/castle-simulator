import Foundation

struct Stage {
    struct Figure: Equatable {
        var id = 0
        var attacker = false
        var kind = 0
        var people = Siege.People.men
        var job = Siege.Job.hold
        var x = 0.0
        var y = 0.0
        var z = 0.0
        var heading = 0.0
        var speed = 0.0
        var hp = 1.0
        var target: Int?
        var fighting = false
        var onWall: Int?
        var foothold = 0.0
        var inside: Int?
        var gone = false
        var routed = false
        var cohesion = 1.0
        var morale = 1.0
        var fatigue = 0.0
        var lastShot = -100.0
        var known = true
        var shown: Bool { hp > 0 && !gone && inside == nil && known }
        var strength: Int { Int((hp * Double(Siege.companySize)).rounded(.up)) }
    }

    var time = 0.0
    var length = 3000.0
    var watch = 1
    var lull = false
    var playerAttacks = true
    var winner: Bool?
    var line = 0
    var figures: [Figure] = []
    var gates = [Double](repeating: 1, count: Site.gates.count)
    var sections = [Double](repeating: 1, count: Siege.sections.count)
    var places = Site.buildings.map { Siege.Place(id: $0.id) }
    var ladders: [Siege.Ladder] = []
    var engines: [Siege.Engine] = []
    var shells: [Siege.Shell] = []
    var night: Double { min(1, max(0, time / length)) }
    var remaining: Double { max(0, length - time) }

    static func length(_ tuning: Siege.Tuning) -> Double { tuning.watch * Double(tuning.lulls.count) }

    init() {}

    init(_ siege: Siege, known seen: Set<Int>? = nil, height: (Double, Double) -> Double) {
        let night = siege.night
        time = siege.clock
        length = Stage.length(siege.tuning)
        watch = siege.watch + 1
        lull = siege.lull
        playerAttacks = siege.start.attacker
        winner = siege.winner
        line = night.line
        gates = night.gates
        sections = night.sections
        places = night.places
        ladders = night.ladders
        engines = night.engines
        shells = night.shells
        figures.reserveCapacity(siege.units.count)
        for (u, c) in zip(siege.units, night.companies) {
            let ground = height(u.x, u.z)
            var f = Figure()
            f.id = u.id
            f.attacker = u.attacker
            f.kind = u.kind
            f.people = c.people
            f.job = c.job
            f.x = u.x
            f.z = u.z
            f.onWall = c.perch
            f.y = c.perch.map { max(ground, Stage.deck($0, u.x, u.z)) } ?? ground
            f.heading = c.heading
            f.hp = u.hp
            f.target = u.target
            f.fighting = u.target != nil
            f.foothold = c.foothold
            f.inside = c.inside
            f.gone = c.gone || c.absent > siege.clock
            f.routed = c.routed
            f.cohesion = c.cohesion
            f.morale = c.morale
            f.fatigue = u.fatigue
            f.lastShot = u.lastShot
            f.known = u.attacker == siege.start.attacker || seen?.contains(u.id) ?? true
            figures.append(f)
        }
    }

    static func deck(_ wall: Int, _ x: Double, _ z: Double) -> Double { Site.deck(Site.Spot(x, z), on: wall) }

    static let jump = 6.0

    static func between(_ a: Stage, _ b: Stage, _ t: Double) -> Stage {
        guard a.figures.count == b.figures.count else { return b }
        let t = min(1, max(0, t))
        var out = b
        out.time = a.time + (b.time - a.time) * t
        let span = b.time - a.time
        for i in b.figures.indices {
            let p = a.figures[i], q = b.figures[i]
            let dx = q.x - p.x, dz = q.z - p.z, far = (dx * dx + dz * dz).squareRoot()
            out.figures[i].speed = span > 0 && far < jump && p.shown ? far / span : 0
            guard far < jump, p.shown, q.shown else { continue }
            out.figures[i].x = p.x + dx * t
            out.figures[i].z = p.z + dz * t
            if p.onWall == q.onWall { out.figures[i].y = p.y + (q.y - p.y) * t }
            let turn = q.heading - p.heading
            out.figures[i].heading = p.heading + atan2(sin(turn), cos(turn)) * t
        }
        return out
    }
}
