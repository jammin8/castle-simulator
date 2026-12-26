import Foundation

@main enum GiantNight {
    static func main() {
        for text in CommandLine.arguments.dropFirst() {
            let two = text.split(separator: "/").compactMap { UInt64($0) }
            guard let first = two.first, let seed = two.last else { continue }
            var weather: Weather!
            var history = Nightfall.History()
            history.begin(Nightfall.night(seed: first, attacker: false, difficulty: 1, history: history))
            let made = Muster(seed: seed, attacker: true, difficulty: 1, history: history, ground: { Double(groundHeight(Float($0), Float($1))) }, sky: { weather.state })
            weather = Weather(seed: made.siege.start.seed, length: made.siege.start.tuning.length, storm: made.siege.start.storm)
            let siege = made.siege, link = made.beasts
            siege.spectating = true
            print("seed", seed, "roster", made.plan.wild.roster.map { "\($0.name) \(Int($0.arrives))" }.joined(separator: ", "))
            for minute in [3, 6, 9, 12, 15, 18, 22, 26] {
                while siege.clock < Double(minute) * 60, siege.winner == nil {
                    siege.tick()
                    weather.step(siege.clock - weather.elapsed)
                    for e in link.drain() where [.killed, .left, .driven, .crash].contains(where: { $0 == e.kind }) {
                        let c = link.beasts.creatures[e.beast]
                        print(String(format: "    %5.0f s", siege.clock), c.name, e.kind, e.reason.map { "\($0)" } ?? "", String(format: "health %.2f at %.0f %.0f", c.health, c.position.x, c.position.z))
                    }
                }
                print("  minute", minute, "clock", Int(siege.clock), "winner", siege.winner.map { "\($0)" } ?? "none")
                for p in link.poses(at: siege.clock) where p.act != .away {
                    print("    ", link.beasts.creatures[p.id].name, p.kind, p.act, p.visible ? "visible" : "hidden", String(format: "x %.1f y %.1f z %.1f ground %.1f health %.2f", p.position.x, p.position.y, p.position.z, groundHeight(Float(p.position.x), Float(p.position.z)), p.health))
                }
                if siege.winner != nil { break }
            }
            fflush(stdout)
        }
    }
}


enum Game { static let sieging = true }
