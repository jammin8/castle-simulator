import Foundation

struct Site {
    struct Spot: Codable, Equatable {
        var x: Double
        var z: Double
        init(_ x: Double, _ z: Double) {
            self.x = x
            self.z = z
        }
    }

    enum Side: String, Codable, CaseIterable { case south, west, north, east }
    enum Ring: String, Codable, CaseIterable { case outer, terrace, keep }
    enum Opening: String, Codable { case gate, postern, watergate, ramp }

    struct Wall: Codable, Equatable {
        var id: Int
        var ring: Ring
        var side: Side
        var from: Spot
        var to: Spot
        var height: Double
        var thickness: Double
        var scalable: Bool
        var breakable: Bool
    }

    struct Gate: Codable, Equatable {
        var id: Int
        var name: String
        var kind: Opening
        var ring: Ring
        var side: Side
        var at: Spot
        var width: Double
    }

    struct Zone: Codable, Equatable {
        var id: Int
        var name: String
        var at: Spot
        var radius: Double
        var height: Double
        var inside: Bool
        var cover: Double
        var engines: Bool
    }

    struct Path: Codable, Equatable {
        var from: Int
        var to: Int
        var width: Double
        var pace: Double
        var gate: Int?
        var hidden: Double
    }

    enum Fabric: String, Codable { case log, plank, stone, stoneAndTimber }

    struct Building: Codable, Equatable {
        var id: Int
        var name: String
        var zone: Int
        var at: Spot
        var width: Double
        var depth: Double
        var height: Double
        var heading: Double
        var fabric: Fabric
        var thatched: Bool
        var garrison: Int
        var fuel: Double
    }

    static let buildings: [Building] = [
        Building(id: 0, name: "Great barn", zone: 4, at: Spot(70, 40), width: 18, depth: 9, height: 9, heading: 0.35, fabric: .plank, thatched: true, garrison: 60, fuel: 1),
        Building(id: 1, name: "Log cabin", zone: 5, at: Spot(-88, 22), width: 9, depth: 6, height: 5, heading: -0.5, fabric: .log, thatched: false, garrison: 20, fuel: 0.7),
        Building(id: 2, name: "Water mill", zone: 4, at: Spot(94, 14), width: 10, depth: 8, height: 9, heading: 0.1, fabric: .stoneAndTimber, thatched: false, garrison: 30, fuel: 0.6),
        Building(id: 3, name: "Farmhouse", zone: 4, at: Spot(84, 44), width: 12, depth: 7, height: 7, heading: 0.9, fabric: .stoneAndTimber, thatched: true, garrison: 30, fuel: 0.6),
        Building(id: 4, name: "Watch hut", zone: 6, at: Spot(-97, -26), width: 6, depth: 5, height: 5, heading: 0.2, fabric: .log, thatched: false, garrison: 12, fuel: 0.6),
        Building(id: 5, name: "Sheepfold", zone: 7, at: Spot(-92, -100), width: 14, depth: 10, height: 3, heading: 0.6, fabric: .stone, thatched: false, garrison: 40, fuel: 0.15),
        Building(id: 6, name: "Toll house", zone: 10, at: Spot(26, -142), width: 10, depth: 7, height: 8, heading: 0, fabric: .stoneAndTimber, thatched: false, garrison: 30, fuel: 0.5),
        Building(id: 7, name: "Ridge shelter", zone: 20, at: Spot(-126, -114), width: 5, depth: 4, height: 3, heading: 0.4, fabric: .stone, thatched: false, garrison: 12, fuel: 0.1),
    ]

    static let west = -150.0
    static let east = 150.0
    static let north = -170.0
    static let south = 95.0

    static let walls: [Wall] = [
        Wall(id: 0, ring: .outer, side: .south, from: Spot(-44, 0), to: Spot(44, 0), height: 6.4, thickness: 4, scalable: true, breakable: true),
        Wall(id: 1, ring: .outer, side: .west, from: Spot(-44, 0), to: Spot(-54, -44), height: 8, thickness: 3.5, scalable: true, breakable: true),
        Wall(id: 2, ring: .outer, side: .west, from: Spot(-54, -44), to: Spot(-46, -96), height: 7, thickness: 3, scalable: true, breakable: true),
        Wall(id: 3, ring: .outer, side: .north, from: Spot(-46, -96), to: Spot(46, -100), height: 7.5, thickness: 4, scalable: true, breakable: true),
        Wall(id: 4, ring: .outer, side: .east, from: Spot(46, -100), to: Spot(56, -52), height: 10, thickness: 3, scalable: false, breakable: true),
        Wall(id: 5, ring: .outer, side: .east, from: Spot(56, -52), to: Spot(44, 0), height: 8, thickness: 3.5, scalable: true, breakable: true),
        Wall(id: 6, ring: .terrace, side: .south, from: Spot(-53.5, -42), to: Spot(53.5, -42), height: 6, thickness: 3, scalable: true, breakable: true),
        Wall(id: 7, ring: .keep, side: .south, from: Spot(-20, -58), to: Spot(20, -58), height: 9, thickness: 4, scalable: false, breakable: true),
        Wall(id: 8, ring: .keep, side: .west, from: Spot(-20, -58), to: Spot(-20, -84), height: 9, thickness: 4, scalable: false, breakable: true),
        Wall(id: 9, ring: .keep, side: .north, from: Spot(-20, -84), to: Spot(20, -84), height: 9, thickness: 4, scalable: false, breakable: true),
        Wall(id: 10, ring: .keep, side: .east, from: Spot(20, -84), to: Spot(20, -58), height: 9, thickness: 4, scalable: false, breakable: true),
    ]

    static let gates: [Gate] = [
        Gate(id: 0, name: "West gate", kind: .gate, ring: .outer, side: .south, at: Spot(-30, 0), width: 7),
        Gate(id: 1, name: "Crown gate", kind: .gate, ring: .outer, side: .south, at: Spot(0, 0), width: 7),
        Gate(id: 2, name: "East gate", kind: .gate, ring: .outer, side: .south, at: Spot(30, 0), width: 7),
        Gate(id: 3, name: "Shepherd's door", kind: .postern, ring: .outer, side: .west, at: Spot(-52, -35), width: 2.4),
        Gate(id: 4, name: "Pass gate", kind: .gate, ring: .outer, side: .north, at: Spot(8, -98), width: 6),
        Gate(id: 5, name: "Water gate", kind: .watergate, ring: .outer, side: .east, at: Spot(52, -35), width: 3),
        Gate(id: 6, name: "West ramp", kind: .ramp, ring: .terrace, side: .south, at: Spot(-28, -42), width: 6),
        Gate(id: 7, name: "East ramp", kind: .ramp, ring: .terrace, side: .south, at: Spot(28, -42), width: 6),
        Gate(id: 8, name: "Keep door", kind: .gate, ring: .keep, side: .south, at: Spot(0, -58), width: 4),
        Gate(id: 9, name: "Keep stair", kind: .postern, ring: .keep, side: .north, at: Spot(-8, -84), width: 2),
    ]

    static let zones: [Zone] = [
        Zone(id: 0, name: "Camp road", at: Spot(0, 78), radius: 30, height: 0, inside: false, cover: 0, engines: true),
        Zone(id: 1, name: "West field", at: Spot(-30, 30), radius: 18, height: 0, inside: false, cover: 0, engines: true),
        Zone(id: 2, name: "Middle field", at: Spot(0, 30), radius: 18, height: 0, inside: false, cover: 0, engines: true),
        Zone(id: 3, name: "East field", at: Spot(30, 30), radius: 18, height: 0, inside: false, cover: 0, engines: true),
        Zone(id: 4, name: "Mill meadow", at: Spot(78, 26), radius: 20, height: -1.5, inside: false, cover: 0.3, engines: true),
        Zone(id: 5, name: "Sheep track", at: Spot(-80, 12), radius: 16, height: 6, inside: false, cover: 0.25, engines: false),
        Zone(id: 6, name: "West shoulder", at: Spot(-84, -34), radius: 20, height: 15, inside: false, cover: 0.15, engines: false),
        Zone(id: 7, name: "High pasture", at: Spot(-78, -88), radius: 22, height: 19, inside: false, cover: 0.1, engines: false),
        Zone(id: 8, name: "Stream gully", at: Spot(80, -34), radius: 13, height: 1, inside: false, cover: 0.6, engines: false),
        Zone(id: 9, name: "Upper stream", at: Spot(82, -92), radius: 13, height: 12, inside: false, cover: 0.45, engines: false),
        Zone(id: 10, name: "Pass road", at: Spot(8, -132), radius: 24, height: 17, inside: false, cover: 0.05, engines: false),
        Zone(id: 11, name: "West ward", at: Spot(-30, -20), radius: 14, height: 0, inside: true, cover: 0.2, engines: false),
        Zone(id: 12, name: "Middle ward", at: Spot(0, -22), radius: 16, height: 0, inside: true, cover: 0.1, engines: true),
        Zone(id: 13, name: "East ward", at: Spot(30, -20), radius: 14, height: 0, inside: true, cover: 0.2, engines: false),
        Zone(id: 14, name: "West terrace", at: Spot(-34, -66), radius: 14, height: 7, inside: true, cover: 0.25, engines: true),
        Zone(id: 15, name: "East terrace", at: Spot(36, -66), radius: 14, height: 7, inside: true, cover: 0.25, engines: true),
        Zone(id: 16, name: "North ward", at: Spot(4, -91), radius: 9, height: 13, inside: true, cover: 0.2, engines: false),
        Zone(id: 17, name: "Keep court", at: Spot(0, -70), radius: 12, height: 10, inside: true, cover: 0.3, engines: false),
        Zone(id: 18, name: "Terrace front", at: Spot(0, -50), radius: 12, height: 6, inside: true, cover: 0.15, engines: true),
        Zone(id: 19, name: "West ridge", at: Spot(-128, -28), radius: 12, height: 40, inside: false, cover: 0.35, engines: false),
        Zone(id: 20, name: "Scree saddle", at: Spot(-122, -118), radius: 12, height: 46, inside: false, cover: 0.3, engines: false),
        Zone(id: 21, name: "East crags", at: Spot(128, -62), radius: 11, height: 36, inside: false, cover: 0.5, engines: false),
    ]

    static let paths: [Path] = [
        Path(from: 0, to: 1, width: 26, pace: 1, gate: nil, hidden: 0),
        Path(from: 0, to: 2, width: 30, pace: 1, gate: nil, hidden: 0),
        Path(from: 0, to: 3, width: 26, pace: 1, gate: nil, hidden: 0),
        Path(from: 0, to: 4, width: 14, pace: 0.85, gate: nil, hidden: 0.3),
        Path(from: 0, to: 5, width: 9, pace: 0.35, gate: nil, hidden: 0.3),
        Path(from: 1, to: 2, width: 30, pace: 1, gate: nil, hidden: 0),
        Path(from: 2, to: 3, width: 30, pace: 1, gate: nil, hidden: 0),
        Path(from: 1, to: 5, width: 12, pace: 0.4, gate: nil, hidden: 0.1),
        Path(from: 3, to: 4, width: 14, pace: 0.8, gate: nil, hidden: 0.15),
        Path(from: 5, to: 6, width: 8, pace: 0.26, gate: nil, hidden: 0.35),
        Path(from: 6, to: 7, width: 14, pace: 0.32, gate: nil, hidden: 0.2),
        Path(from: 7, to: 10, width: 12, pace: 0.24, gate: nil, hidden: 0.15),
        Path(from: 4, to: 8, width: 7, pace: 0.3, gate: nil, hidden: 0.7),
        Path(from: 8, to: 9, width: 5, pace: 0.24, gate: nil, hidden: 0.7),
        Path(from: 9, to: 10, width: 8, pace: 0.22, gate: nil, hidden: 0.4),
        Path(from: 1, to: 11, width: 7, pace: 1, gate: 0, hidden: 0),
        Path(from: 2, to: 12, width: 7, pace: 1, gate: 1, hidden: 0),
        Path(from: 3, to: 13, width: 7, pace: 1, gate: 2, hidden: 0),
        Path(from: 6, to: 11, width: 2.4, pace: 0.5, gate: 3, hidden: 0.4),
        Path(from: 8, to: 13, width: 3, pace: 0.5, gate: 5, hidden: 0.5),
        Path(from: 10, to: 16, width: 6, pace: 0.9, gate: 4, hidden: 0),
        Path(from: 11, to: 12, width: 16, pace: 1, gate: nil, hidden: 0),
        Path(from: 12, to: 13, width: 16, pace: 1, gate: nil, hidden: 0),
        Path(from: 11, to: 14, width: 6, pace: 0.7, gate: 6, hidden: 0),
        Path(from: 13, to: 15, width: 6, pace: 0.7, gate: 7, hidden: 0),
        Path(from: 14, to: 18, width: 10, pace: 1, gate: nil, hidden: 0),
        Path(from: 15, to: 18, width: 10, pace: 1, gate: nil, hidden: 0),
        Path(from: 14, to: 16, width: 6, pace: 0.7, gate: nil, hidden: 0),
        Path(from: 15, to: 16, width: 6, pace: 0.7, gate: nil, hidden: 0),
        Path(from: 18, to: 17, width: 4, pace: 0.8, gate: 8, hidden: 0),
        Path(from: 16, to: 17, width: 2, pace: 0.5, gate: 9, hidden: 0),
        Path(from: 5, to: 19, width: 4, pace: 0.3, gate: nil, hidden: 0.6),
        Path(from: 19, to: 6, width: 4, pace: 0.3, gate: nil, hidden: 0.3),
        Path(from: 19, to: 20, width: 3, pace: 0.25, gate: nil, hidden: 0.7),
        Path(from: 20, to: 7, width: 4, pace: 0.3, gate: nil, hidden: 0.3),
        Path(from: 20, to: 10, width: 3, pace: 0.25, gate: nil, hidden: 0.6),
        Path(from: 4, to: 21, width: 3, pace: 0.18, gate: nil, hidden: 0.7),
        Path(from: 21, to: 9, width: 3, pace: 0.25, gate: nil, hidden: 0.6),
    ]

    static func height(_ x: Double, _ z: Double) -> Double {
        var total = 0.0, sum = 0.0
        for zone in zones {
            let d = max(0, hypot(x - zone.at.x, z - zone.at.z) - zone.radius * 0.7)
            let w = 1 / (1 + pow(d / 5, 4))
            total += w * zone.height
            sum += w
        }
        return total / max(sum, 1e-9)
    }

    static func neighbours(_ zone: Int) -> [Path] {
        paths.filter { $0.from == zone || $0.to == zone }
    }

    static func faults() -> [String] {
        var out = [String]()
        for (i, z) in zones.enumerated() where z.id != i { out.append("zone \(i)") }
        for (i, g) in gates.enumerated() where g.id != i { out.append("gate \(i)") }
        for (i, w) in walls.enumerated() where w.id != i { out.append("wall \(i)") }
        for (id, inner) in bends.sorted(by: { $0.key < $1.key }) {
            guard walls.indices.contains(id) else { out.append("bends name wall \(id), which does not exist"); continue }
            let line = walls[id].line
            for i in 1..<line.count where hypot(line[i].x - line[i - 1].x, line[i].z - line[i - 1].z) < 0.3 { out.append("wall \(id) has a leg \(i - 1) of no length: bends hold only the inner points") }
            if inner.isEmpty { out.append("wall \(id) has an empty list of bends") }
        }
        for (id, heights) in walks.sorted(by: { $0.key < $1.key }) {
            guard walls.indices.contains(id) else { out.append("walks name wall \(id), which does not exist"); continue }
            let legs = course.spans[id].count
            if heights.count != legs { out.append("wall \(id) has \(heights.count) walk heights for \(legs) legs") }
        }
        for (id, stairs) in steps.sorted(by: { $0.key < $1.key }) {
            guard walls.indices.contains(id) else { out.append("steps name wall \(id), which does not exist"); continue }
            let legs = course.legs.filter { $0.wall == id }
            for (bend, long) in stairs.sorted(by: { $0.key < $1.key }) {
                guard bend > 0, bend < legs.count else { out.append("wall \(id) has steps at bend \(bend), which does not exist"); continue }
                guard let a = legs[bend - 1].walk, let b = legs[bend].walk, a != b else { out.append("wall \(id) has steps at bend \(bend) without a change of height"); continue }
                if long <= 0 || long > (a < b ? legs[bend - 1] : legs[bend]).length { out.append("wall \(id) has steps of \(long) m at bend \(bend), longer than their leg") }
            }
        }
        for (name, table) in [("sill", gateSills), ("height", gateHeights), ("strength", gateStrengths)] {
            for id in table.keys.sorted() where !gates.indices.contains(id) { out.append("gate \(name) names gate \(id), which does not exist") }
        }
        for g in gates {
            let near = walls.filter { $0.ring == g.ring }.map { course.gap(g.at, to: $0.id) }.min() ?? 99
            if near > 1.5 { out.append("\(g.name) is \(near) m from its wall") }
            if !paths.contains(where: { $0.gate == g.id }) { out.append("\(g.name) has no path") }
            let l = course.legs[course.gates[g.id]], s = l.share(g.at) * l.length
            if min(s, l.length - s) - g.width / 2 < 0.3 { out.append("\(g.name) does not fit on its leg") }
        }
        for (i, b) in buildings.enumerated() {
            if b.id != i { out.append("building \(i)") }
            let z = zones[b.zone]
            if hypot(b.at.x - z.at.x, b.at.z - z.at.z) > z.radius + 4 { out.append("\(b.name) is outside \(z.name)") }
            if b.at.x < west || b.at.x > east || b.at.z < north || b.at.z > south { out.append("\(b.name) is off the map") }
        }
        var seen: Set<Int> = [0], queue = [0]
        while let at = queue.popLast() {
            for p in neighbours(at) {
                let next = p.from == at ? p.to : p.from
                if seen.insert(next).inserted { queue.append(next) }
            }
        }
        if seen.count != zones.count { out.append("unreachable zones \(Set(zones.map(\.id)).subtracting(seen))") }
        return out
    }

    static func distance(_ p: Spot, _ a: Spot, _ b: Spot) -> Double {
        let dx = b.x - a.x, dz = b.z - a.z
        let t = min(1, max(0, ((p.x - a.x) * dx + (p.z - a.z) * dz) / max(dx * dx + dz * dz, 1e-9)))
        return hypot(p.x - a.x - t * dx, p.z - a.z - t * dz)
    }
}

extension Site {
    struct Leg: Equatable, Sendable {
        let wall: Int
        let index: Int
        let from: Spot
        let to: Spot
        let start: Double
        let length: Double
        let along: Spot
        let out: Spot
        let low: Spot
        let high: Spot
        let thickness: Double
        let height: Double
        let walk: Double?
        let first: Bool
        let last: Bool

        func share(_ p: Spot) -> Double {
            let dx = to.x - from.x, dz = to.z - from.z
            return min(1, max(0, ((p.x - from.x) * dx + (p.z - from.z) * dz) / max(dx * dx + dz * dz, 1e-9)))
        }

        func point(_ share: Double) -> Spot { Spot(from.x + (to.x - from.x) * share, from.z + (to.z - from.z) * share) }

        func offset(_ p: Spot) -> Double { (p.x - from.x) * out.x + (p.z - from.z) * out.z }

        func gap(_ p: Spot) -> Double { Site.distance(p, from, to) }
    }

    struct Foot: Equatable, Sendable {
        let leg: Int
        let at: Spot
        let share: Double
        let run: Double
        let gap: Double
        let offset: Double
    }

    struct Course: Sendable {
        let legs: [Leg]
        let spans: [Range<Int>]
        let lengths: [Double]
        let gates: [Int]
        let terrace: Int

        init(walls: [Wall], lines: [[Spot]], walks: [[Double]], gates: [Gate]) {
            var legs = [Leg](), spans = [Range<Int>](), lengths = [Double]()
            for w in walls {
                let line = lines[w.id], walk = walks[w.id], a = line[0], b = line[line.count - 1]
                let face = w.side == .south ? Spot(0, 1) : w.side == .north ? Spot(0, -1) : w.side == .west ? Spot(-1, 0) : Spot(1, 0)
                let turn = (b.x - a.x) * face.z - (b.z - a.z) * face.x < 0 ? -1.0 : 1.0
                let begin = legs.count
                var start = 0.0
                for i in 1..<line.count {
                    let p = line[i - 1], q = line[i], dx = q.x - p.x, dz = q.z - p.z, l = max(hypot(dx, dz), 1e-9)
                    legs.append(Leg(
                        wall: w.id, index: i - 1, from: p, to: q, start: start, length: l,
                        along: Spot(dx / l, dz / l), out: Spot(-dz / l * turn, dx / l * turn),
                        low: Spot(min(p.x, q.x), min(p.z, q.z)), high: Spot(max(p.x, q.x), max(p.z, q.z)),
                        thickness: w.thickness, height: w.height, walk: i - 1 < walk.count ? walk[i - 1] : nil,
                        first: i == 1, last: i == line.count - 1))
                    start += l
                }
                spans.append(begin..<legs.count)
                lengths.append(start)
            }
            self.legs = legs
            self.spans = spans
            self.lengths = lengths
            self.gates = gates.map { g in
                var best = 0, near = Double.infinity
                for w in walls where w.ring == g.ring {
                    for k in spans[w.id] {
                        let d = legs[k].gap(g.at)
                        if d < near { near = d; best = k }
                    }
                }
                return best
            }
            terrace = walls.first { $0.ring == .terrace }?.id ?? 0
        }

        func legs(of wall: Int) -> ArraySlice<Leg> { legs[spans[wall]] }

        func foot(_ p: Spot, on wall: Int) -> Foot {
            var best = spans[wall].lowerBound, near = Double.infinity, off = 0.0
            for k in spans[wall] {
                let d = legs[k].gap(p)
                guard d <= near + 1e-9 else { continue }
                let o = legs[k].offset(p)
                if d < near - 1e-9 || abs(o) > abs(off) { best = k; off = o }
                near = min(near, d)
            }
            let g = legs[best], share = g.share(p)
            return Foot(leg: best, at: g.point(share), share: share, run: g.start + share * g.length, gap: near, offset: off)
        }

        func gap(_ p: Spot, to wall: Int) -> Double {
            var near = Double.infinity
            for k in spans[wall] { near = min(near, legs[k].gap(p)) }
            return near
        }

        func leg(at run: Double, on wall: Int) -> Int {
            var k = spans[wall].upperBound - 1
            while k > spans[wall].lowerBound, legs[k].start > run { k -= 1 }
            return k
        }

        func measure(_ p: Spot, on wall: Int) -> (leg: Int, run: Double, offset: Double) {
            let f = foot(p, on: wall), g = legs[f.leg]
            let s = (p.x - g.from.x) * g.along.x + (p.z - g.from.z) * g.along.z
            let free = (s >= 0 || g.first) && (s <= g.length || g.last)
            return (f.leg, free ? g.start + s : f.run, f.offset)
        }

        func place(_ run: Double, _ offset: Double = 0, on wall: Int) -> Spot {
            let g = legs[leg(at: run, on: wall)], s = run - g.start
            return Spot(g.from.x + g.along.x * s + g.out.x * offset, g.from.z + g.along.z * s + g.out.z * offset)
        }

        func inside(_ p: Spot, walls: Range<Int>) -> Bool {
            var inside = false
            for wall in walls {
                for k in spans[wall] {
                    let a = legs[k].from, b = legs[k].to
                    if (a.z > p.z) != (b.z > p.z), p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x { inside.toggle() }
                }
            }
            return inside
        }
    }

    static let bends: [Int: [Spot]] = [:]
    static let walks: [Int: [Double]] = [:]
    static let steps: [Int: [Int: Double]] = [:]
    static let course = Course(
        walls: walls, lines: walls.map { [$0.from] + (bends[$0.id] ?? []) + [$0.to] }, walks: walls.map { walks[$0.id] ?? [] }, gates: gates)
    struct Tower: Codable, Equatable, Sendable {
        var id: Int
        var name: String
        var at: Spot
        var radius: Double
        var foot: Double
        var top: Double
        var wall: Int?
        var half: Spot? = nil
        var turn = 0.0

        func gap(_ p: Spot) -> Double {
            let x = p.x - at.x, z = p.z - at.z
            guard let half else { return (x * x + z * z).squareRoot() - radius }
            let c = cos(turn), s = sin(turn)
            let u = abs(x * c - z * s) - half.x, v = abs(x * s + z * c) - half.z
            return min(0, max(u, v)) + (max(0, u) * max(0, u) + max(0, v) * max(0, v)).squareRoot()
        }
    }

    static let towers: [Tower] = []
    static let gateSills: [Int: Double] = [:]
    static let gateHeights: [Int: Double] = [:]
    static let gateStrengths: [Int: Double] = [:]
    static let mark: UInt64 = {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        func add(_ v: UInt64) { for i in 0..<8 { h = (h ^ (v >> UInt64(8 * i) & 255)) &* 0x100_0000_01b3 } }
        func add(_ v: Double) { add((v == 0 ? 0 : v).bitPattern) }
        func add(_ p: Spot) { add(p.x); add(p.z) }
        for g in course.legs { add(UInt64(g.wall)); add(g.from); add(g.to); add(g.thickness); add(g.height); add(g.walk ?? -1) }
        for g in gates { add(g.at); add(g.width); add(gateSills[g.id] ?? -1); add(gateHeights[g.id] ?? -1); add(gateStrengths[g.id] ?? -1) }
        for z in zones { add(z.at); add(z.radius); add(z.height) }
        for b in buildings { add(b.at); add(b.width); add(b.depth); add(b.height); add(b.heading) }
        for t in towers { add(t.at); add(t.radius); add(t.foot); add(t.top); if let h = t.half { add(h); add(t.turn) } }
        for (w, s) in steps.sorted(by: { $0.key < $1.key }) { for (b, l) in s.sorted(by: { $0.key < $1.key }) { add(UInt64(w)); add(UInt64(b)); add(l) } }
        for p in paths { add(UInt64(p.from)); add(UInt64(p.to)); add(p.width); add(UInt64(p.gate ?? 255)) }
        return h
    }()

    static let outerWalls = 0..<6
    static let keepWalls = 7..<11

    static func deck(_ p: Spot, on wall: Int) -> Double {
        let f = course.foot(p, on: wall), g = course.legs[f.leg]
        return g.walk.map { climb(f, $0) } ?? height(f.at.x, f.at.z) + g.height
    }

    private static func climb(_ f: Foot, _ walk: Double) -> Double {
        let g = course.legs[f.leg]
        guard let long = steps[g.wall] else { return walk }
        let s = f.run - g.start, rest = g.length - s
        if !g.last, let l = long[g.index + 1], rest < l, let up = course.legs[f.leg + 1].walk, up > walk { return up + (walk - up) * rest / l }
        if !g.first, let l = long[g.index], s < l, let up = course.legs[f.leg - 1].walk, up > walk { return up + (walk - up) * s / l }
        return walk
    }

    static func lift(_ p: Spot, on wall: Int, ground: Double? = nil) -> Double {
        let f = course.foot(p, on: wall), g = course.legs[f.leg]
        return g.walk.map { climb(f, $0) - (ground ?? height(p.x, p.z)) } ?? g.height
    }

    static func inside(_ p: Spot) -> Bool { course.inside(p, walls: outerWalls) }

    static func level(_ p: Spot) -> Int {
        guard inside(p) else { return 0 }
        if course.inside(p, walls: keepWalls) { return 3 }
        return course.foot(p, on: course.terrace).offset < 0 ? 2 : 1
    }
}

extension Site.Wall {
    var line: [Site.Spot] { [from] + (Site.bends[id] ?? []) + [to] }
    var legs: ArraySlice<Site.Leg> { Site.course.legs(of: id) }
    func gap(_ p: Site.Spot) -> Double { Site.course.gap(p, to: id) }
}
