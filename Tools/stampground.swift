import Foundation

@main struct StampGround {
    static func main() {
        guard CommandLine.arguments.count == 2 else { print("stampground <folder of a round>"); exit(2) }
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("plan.json")), let plan = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let walls = plan["walls"] as? [String: [String: Any]] else { print("NOT MARKED: no plan beside the ground"); exit(1) }
        var worst = 0.0, name = ""
        for (id, wall) in walls {
            guard let line = wall["line"] as? [[Double]], let own = Site.walls.first(where: { String($0.id) == id }) else { print("NOT MARKED: Site has no wall \(id)"); exit(1) }
            let ours = own.line
            guard ours.count == line.count else { print("NOT MARKED: wall \(id) has \(line.count) points in the plan and \(ours.count) in Site"); exit(1) }
            for (p, q) in zip(line, ours) where hypot(p[0] - q.x, p[1] - q.z) > worst { worst = hypot(p[0] - q.x, p[1] - q.z); name = id }
        }
        guard walls.count == Site.walls.count, worst < 0.02 else { print("NOT MARKED: \(walls.count) walls in the plan, \(Site.walls.count) in Site; wall \(name) differs by \(worst) m"); exit(1) }
        guard Underfoot.stamp(folder, mark: Site.mark), Underfoot.fault(folder, mark: Site.mark) == nil else { print("NOT MARKED: \(Underfoot.fault(folder, mark: Site.mark) ?? "cannot write")"); exit(1) }
        print("MARKED \(String(Site.mark, radix: 16))")
    }
}
