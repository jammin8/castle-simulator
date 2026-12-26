import Foundation

@main
struct RouteCheck {
    static func main() {
        var failed = false
        for path in Site.paths where !Site.zones[path.from].inside {
            let line = groundRoute(from: path.from, to: path.to)
            var shut = 0, climb = 0, count = 0, steepest: Float = 0
            for (a, b) in zip(line, line.dropFirst()) {
                let steps = max(1, Int(hypot(b.x - a.x, b.z - a.z) * 2))
                for i in 0...steps {
                    let t = Double(i) / Double(steps)
                    let ground = surveyGround(Float(a.x + (b.x - a.x) * t), Float(a.z + (b.z - a.z) * t))
                    count += 1
                    steepest = max(steepest, ground.slope)
                    if ground.reading == .climbable { climb += 1 }
                    if ground.reading == .impassable { shut += 1 }
                }
            }
            if line.count < 2 || shut > 0 { failed = true }
            print("\(path.from)-\(path.to): \(line.count) points, steepest \(steepest), climbing \(climb)/\(count), impassable \(shut)")
        }
        for zone in Site.zones {
            let error = abs(Double(groundHeight(Float(zone.at.x), Float(zone.at.z))) - zone.height)
            if error > 0.5 { failed = true; print("\(zone.name) is \(error) from its height") }
        }
        print(failed ? "FAILED" : "PASSED")
        exit(failed ? 1 : 0)
    }
}
