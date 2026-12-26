import Foundation

private func oldInside(_ x: Double, _ z: Double) -> Bool {
    var inside = false
    for wall in Site.walls where wall.ring == .outer {
        let a = wall.from, b = wall.to
        if (a.z > z) != (b.z > z) && x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x { inside.toggle() }
    }
    return inside
}

@main
struct ValleyWalls {
    static func main() {
        var spots = [Site.Spot]()
        for i in stride(from: -150.0, through: 150, by: 0.37) { for j in stride(from: -190.0, through: 120, by: 0.37) { spots.append(Site.Spot(Double(Float(i)), Double(Float(j)))) } }
        for wall in Site.walls { for k in 0...400 { let t = Double(k) / 400; spots.append(Site.Spot(wall.from.x + (wall.to.x - wall.from.x) * t, wall.from.z + (wall.to.z - wall.from.z) * t)) } }
        var busy = 0, wear = 0, within = 0, yes = 0
        for p in spots {
            for m in [1.5, 5.0] {
                let a = oldInside(p.x, p.z) || Site.walls.contains { Site.distance(p, $0.from, $0.to) < $0.thickness / 2 + m }
                let b = Site.inside(p) || Site.walls.contains { $0.gap(p) < $0.thickness / 2 + m }
                if a != b { busy += 1 }
                if a { yes += 1 }
            }
            if oldInside(p.x, p.z) != Site.inside(p) { within += 1 }
            let a = Site.walls.filter { $0.ring == .outer }.map { Float(Site.distance(p, $0.from, $0.to)) }.min() ?? 99
            let b = Site.walls.filter { $0.ring == .outer }.map { Float($0.gap(p)) }.min() ?? 99
            if a.bitPattern != b.bitPattern { wear += 1 }
        }
        let clock = ContinuousClock()
        var n = 0
        let old = clock.measure { for p in spots where oldInside(p.x, p.z) || Site.walls.contains(where: { Site.distance(p, $0.from, $0.to) < $0.thickness / 2 + 1.5 }) { n += 1 } }
        let new = clock.measure { for p in spots where Site.inside(p) || Site.walls.contains(where: { $0.gap(p) < $0.thickness / 2 + 1.5 }) { n -= 1 } }
        print("\(spots.count) places, \(yes) blocked answers; different: inside \(within), blocked \(busy), distance for wear \(wear); count \(n); old \(old), new \(new)")
        print(within + busy + wear + abs(n) == 0 ? "PASSED" : "FAILED")
        exit(within + busy + wear + abs(n) == 0 ? 0 : 1)
    }
}
