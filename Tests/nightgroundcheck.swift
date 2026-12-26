import Foundation

@main enum NightGround {
    static func main() throws {
        func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
        guard let folder = GreyWorld.newest() else { print("no round with world.vmsh and plan.json"); exit(1) }
        let from = now()
        let world = try GreyWorld(folder)
        print(folder, "read in", String(format: "%.2f s", now() - from), world.mesh.points.count, "points", world.mesh.kinds.count, "faces", world.floors.level.count, "crossings")
        let f = world.floors
        print("reached ground cells", f.main.filter { $0 >= 0 }.count, "of", f.main.count, "firm", f.firm.filter { $0 }.count, "floors reached", f.reached.filter { $0 }.count)
        for z in Site.zones { let p = world.world(z.at.x, z.at.z); print("zone", z.id, z.name, String(format: "(%.1f, %.1f) y %.2f", p.x, p.z, f.ground(p.x, p.z)), f.open(p.x, p.z) ? "open" : "SHUT") }
        for g in Site.gates { let p = world.world(g.at.x, g.at.z), q = world.gate(g.id)!; print("gate", g.id, g.name, String(format: "bent to (%.2f, %.2f), plan (%.2f, %.2f), y %.2f, sill %.2f", p.x, p.z, q.at[0], q.at[1], f.ground(p.x, p.z), q.sill), f.open(p.x, p.z) ? "open" : "SHUT") }
        for w in Site.walls { let x = (w.from.x + w.to.x) / 2, z = (w.from.z + w.to.z) / 2, c = world.crest(w.id, x, z); print("wall", w.id, String(format: "middle (%.1f, %.1f) walk %.1f found %.2f", c.at.x, c.at.y, c.walk, world.deck(w.id, x, z)), "stairs", world.climbs.filter { $0.wall == w.id }.count) }
        var worst = (0.0, 0.0, 0.0), folds: [(Double, Double, Double)] = [], off = 0
        for i in -280...280 { for j in -330...180 {
            let x = Double(i) / 2, z = Double(j) / 2, p = world.world(x, z), b = world.battle(p.x, p.z), e = hypot(b.x - x, b.z - z)
            if e > 0.05 { off += 1 }
            if e > worst.0 { worst = (e, x, z) }
            let px = world.world(x + 0.5, z), pz = world.world(x, z + 0.5), area = ((px.x - p.x) * (pz.z - p.z) - (px.z - p.z) * (pz.x - p.x)) * 4
            if area < 0.3 { folds.append((area, x, z)) }
        } }
        print("there and back", String(format: "%.3f m at worst, at (%.1f, %.1f); %d of 286671 spots over 5 cm; %d squeezed under 0.3", worst.0, worst.1, worst.2, off, folds.count))
        for q in folds.sorted(by: { $0.0 < $1.0 }).prefix(8) { print(String(format: "  squeezed %.2f at (%.1f, %.1f)", q.0, q.1, q.2)) }
        for g in Site.gates {
            let q = world.gate(g.id)!, o = world.outward(gate: g.id)
            print("through", g.name)
            for d in Swift.stride(from: -8.0, through: 8, by: 1) { let x = q.at[0] + o.x * d, z = q.at[1] + o.y * d; print(String(format: "  %+.0f (%.1f, %.1f) ground %.2f ", d, x, z, f.ground(x, z)), f.open(x, z) ? "open" : "SHUT", f.column(x, z)) }
        }
        for s in world.strange { print("strange", s.name, s.line.map { String(format: "(%.1f, %.1f, %.1f)", $0.x, $0.y, $0.z) }.joined(separator: " "), "column", f.column(s.line[0].x, s.line[0].z)) }
        let list = world.issues()
        let text = list.enumerated().map { "\($0.offset + 1). [\($0.element.subject)] \($0.element.text)" }.joined(separator: "\n")
        let out = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("--") } ?? "Build/Night/disagree.txt"
        try? FileManager.default.createDirectory(atPath: (out as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try text.write(toFile: out, atomically: true, encoding: .utf8)
        print(list.count, "places where battle and world disagree, written to", out)
    }
}
