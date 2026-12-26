import Foundation

@main enum NightLog {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        func value(_ name: String) -> String? { CommandLine.arguments.first { $0.hasPrefix("--\(name)=") }.map { String($0.dropFirst(name.count + 3)) } }
        guard let folder = GreyWorld.newest() else { print("no round with world.vmsh and plan.json"); exit(1) }
        let from = GreyNight.now(), world = try GreyWorld(folder)
        print(folder, "read in", String(format: "%.1f s", GreyNight.now() - from))
        let night = GreyNight(world: world, seed: value("seed").flatMap(UInt64.init) ?? 1, seat: value("seat").flatMap(GreyNight.Seat.init) ?? .watch)
        let speed = value("speed").flatMap(Double.init) ?? 16, until = value("until").flatMap(Double.init) ?? 1e9, begun = GreyNight.now()
        var told = 0.0
        while !night.done, night.clock < until {
            night.advance(speed / 30)
            night.film(1.0 / 30)
            if night.clock - told >= 300 { told = night.clock; print(GreyNight.watch(told), String(format: "%.1f s", GreyNight.now() - begun), night.people.count, "seen,", night.fallen.count, "fallen", String(format: "siege %.0f sight %.0f crowd %.0f placing %.0f director %.0f", night.cost.siege, night.cost.sight, night.cost.crowd, night.cost.people, night.cost.camera)) }
        }
        night.finish()
        let out = value("out") ?? "Build/Night/log.txt"
        try? FileManager.default.createDirectory(atPath: (out as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try night.report().write(toFile: out, atomically: true, encoding: .utf8)
        print(night.report().split(separator: "\n").suffix(36).joined(separator: "\n"))
    }
}
