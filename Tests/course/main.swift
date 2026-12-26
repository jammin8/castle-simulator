import Foundation

typealias Spot = Site.Spot
var bad = 0
func say(_ ok: Bool, _ text: String) { print(ok ? "ok  " : "BAD ", text); if !ok { bad += 1 } }
var rng = SystemRandomNumberGenerator()
func any() -> Spot { Spot(Double.random(in: -150...150, using: &rng), Double.random(in: -170...95, using: &rng)) }

func oldDeck(_ wall: Int, _ x: Double, _ z: Double) -> Double {
    let w = Site.walls[wall]
    let dx = w.to.x - w.from.x, dz = w.to.z - w.from.z
    let t = min(1, max(0, ((x - w.from.x) * dx + (z - w.from.z) * dz) / (dx * dx + dz * dz)))
    return Site.height(w.from.x + dx * t, w.from.z + dz * t) + w.height
}
func oldInside(_ x: Double, _ z: Double, _ ring: Site.Ring) -> Bool {
    var inside = false
    for wall in Site.walls where wall.ring == ring {
        let a = wall.from, b = wall.to
        if (a.z > z) != (b.z > z) && x < (b.x - a.x) * (z - a.z) / (b.z - a.z) + a.x { inside.toggle() }
    }
    return inside
}
func oldOut(_ wall: Int) -> Spot {
    let w = Site.walls[wall]
    let dx = w.to.x - w.from.x, dz = w.to.z - w.from.z, l = hypot(dx, dz)
    var n = Spot(-dz / l, dx / l)
    let core = w.ring == .keep ? Site.zones[17].at : w.ring == .terrace ? Site.zones[16].at : Site.zones[18].at
    let mid = Spot((w.from.x + w.to.x) / 2, (w.from.z + w.to.z) / 2)
    if n.x * (mid.x - core.x) + n.z * (mid.z - core.z) < 0 { n = Spot(-n.x, -n.z) }
    return n
}
func oldLevel(_ p: Spot) -> Int {
    guard oldInside(p.x, p.z, .outer) else { return 0 }
    if oldInside(p.x, p.z, .keep) { return 3 }
    let f = Site.walls[6].from, o = oldOut(6)
    return (p.x - f.x) * o.x + (p.z - f.z) * o.z < 0 ? 2 : 1
}

let points = (0..<200_000).map { _ in any() }
say(Site.course.legs.count == 11, "today: 11 walls, 11 legs")
say((0..<11).allSatisfy { Site.course.legs[$0].out == oldOut($0) }, "today: outward the same as in Siege")
var same = true
for p in points.prefix(20_000) { for w in 0..<11 where Site.deck(p, on: w) != oldDeck(w, p.x, p.z) { same = false } }
say(same, "today: height of the walk the same as in Stage, bit for bit")
say(points.allSatisfy { p in Site.walls.allSatisfy { Site.course.gap(p, to: $0.id) == Site.distance(p, $0.from, $0.to) && Site.course.foot(p, on: $0.id).gap == Site.distance(p, $0.from, $0.to) } }, "today: distance the same, bit for bit")
say(points.allSatisfy { Site.level($0) == oldLevel($0) }, "today: ring the same as in Siege")
say(points.allSatisfy { p in (0..<11).allSatisfy { Site.lift(p, on: $0) == Site.walls[$0].height } }, "today: lift is the wall's height")
let gateWall = Site.gates.map { g in Site.walls.filter { $0.ring == g.ring }.min { Site.distance(g.at, $0.from, $0.to) < Site.distance(g.at, $1.from, $1.to) }!.id }
say(Site.course.gates.map { Site.course.legs[$0].wall } == gateWall, "today: each gate on the same wall as in Siege")
var worst = 0.0
for p in points { for w in 0..<11 { let m = Site.course.measure(p, on: w), q = Site.course.place(m.run, m.offset, on: w); worst = max(worst, hypot(q.x - p.x, q.z - p.z)) } }
say(worst < 1e-9, "today: measure and place undo each other, worst \(worst) m")

let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))) as! [String: Any]
let planWalls = raw["walls"] as! [String: [String: Any]], planGates = raw["gates"] as! [String: [String: Any]]
func spot(_ a: Any) -> Spot { let n = (a as! [NSNumber]).map(\.doubleValue); return Spot(n[0], n[1]) }
let lines = (0..<11).map { (planWalls["\($0)"]!["line"] as! [Any]).map(spot) }
let walks = (0..<11).map { (planWalls["\($0)"]!["walk"] as! [NSNumber]).map(\.doubleValue) }
let gates = Site.gates.map { g -> Site.Gate in var g = g; g.at = spot(planGates["\(g.id)"]!["at"]!); g.width = (planGates["\(g.id)"]!["width"] as! NSNumber).doubleValue; return g }
let plan = Site.Course(walls: Site.walls, lines: lines, walks: walks, gates: gates)
print("plan:", plan.legs.count, "legs, lengths", plan.lengths.map { ($0 * 10).rounded() / 10 })
say((0..<11).allSatisfy { walks[$0].count == lines[$0].count - 1 }, "plan: one walk height for each leg")
for g in gates {
    let k = plan.gates[g.id], leg = plan.legs[k], want = planGates["\(g.id)"]!
    say(leg.wall == (want["wall"] as! NSNumber).intValue && leg.index == (want["leg"] as! NSNumber).intValue && leg.gap(g.at) < 0.6, "plan: \(g.name) on wall \(leg.wall), leg \(leg.index), \((leg.gap(g.at) * 100).rounded()) cm from the line")
}
var flips = 0, off = 0.0
for l in plan.legs {
    let m = l.point(0.5)
    for s in [0.5, 1.0] {
        let o = Spot(m.x + l.out.x * s, m.z + l.out.z * s), i = Spot(m.x - l.out.x * s, m.z - l.out.z * s)
        if plan.foot(o, on: l.wall).offset <= 0 || plan.foot(i, on: l.wall).offset >= 0 { flips += 1; print("   flip at wall", l.wall, "leg", l.index) }
        if l.wall < 6, plan.inside(o, walls: 0..<6) || !plan.inside(i, walls: 0..<6) { flips += 1; print("   outward wrong at wall", l.wall, "leg", l.index) }
        if l.wall > 6, plan.inside(o, walls: 7..<11) || !plan.inside(i, walls: 7..<11) { flips += 1; print("   outward wrong at wall", l.wall, "leg", l.index) }
    }
}
say(flips == 0, "plan: every leg looks outward")
var wrongSide = 0, far = 0
for p in points.prefix(100_000) {
    var near = 0, gap = Double.infinity
    for w in 0..<6 { let d = plan.gap(p, to: w); if d < gap { gap = d; near = w } }
    guard gap > 0.01 else { continue }
    let ends = [lines[near].first!, lines[near].last!].contains { hypot($0.x - p.x, $0.z - p.z) <= gap + 1e-6 }
    if ends { continue }
    far += 1
    if (plan.foot(p, on: near).offset < 0) != plan.inside(p, walls: 0..<6) { wrongSide += 1 }
}
say(wrongSide == 0, "plan: side of the nearest wall agrees with inside at \(far) places, \(wrongSide) wrong")
worst = 0
for w in 0..<11 { for l in plan.legs(of: w) { for t in stride(from: 0.02, to: 1, by: 0.02) { for o in [-1.0, 0, 1.5] {
    let run = l.start + t * l.length, p = plan.place(run, o, on: w), m = plan.measure(p, on: w)
    if abs(o) < min(t, 1 - t) * l.length * 0.5 { worst = max(worst, abs(m.run - run), abs(m.offset - o)) }
} } } }
say(worst < 1e-9, "plan: measure and place undo each other away from the corners, worst \(worst)")
let clock = ContinuousClock()
var sum = 0.0
for (name, c) in [("today", Site.course), ("plan", plan)] {
    let t = clock.measure { for p in points { for w in 0..<11 { sum += c.gap(p, to: w) } } }
    let u = clock.measure { for p in points { for w in 0..<11 { sum += c.foot(p, on: w).offset } } }
    let n = Double(points.count * 11), ns = { (d: Duration) in Double(d.components.attoseconds) / 1e9 + Double(d.components.seconds) * 1e9 }
    print("cost", name, "gap \((ns(t) / n * 10).rounded() / 10) ns, foot \((ns(u) / n * 10).rounded() / 10) ns", sum.isFinite ? "" : "x")
}
say(Site.mark == Site.mark && Site.mark != 0, "mark of today's plan: \(String(Site.mark, radix: 16))")
print(bad == 0 ? "ALL GOOD" : "\(bad) BAD")
exit(bad == 0 ? 0 : 1)
