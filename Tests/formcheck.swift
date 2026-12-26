import Foundation

@main
struct FormCheck {
    static func main() throws {
        let given = CommandLine.arguments.dropFirst().first
        let path = given ?? NSTemporaryDirectory() + "/sample.form"
        if given == nil { try FormSample.write(path, grid: 6) }
        let world = try FormWorld(path: path)
        var failed = false
        func expect(_ ok: Bool, _ text: String) { print(ok ? "ok  " : "FAIL", text); if !ok { failed = true } }
        let faults = world.inspect()
        faults.prefix(20).forEach { print("  ", $0) }
        expect(faults.isEmpty, "data is consistent, \(world.tiles.count) tiles, \(world.depth) levels")
        if given != nil { print("depth to rock at (0, 80):", world.depthToRock(0, 80).map { "\($0) m" } ?? "none") }
        let least = world.smallestScale
        expect(least < 1900, "the glide needs a scale of at least \(Int(least)); the game's own is about 1940 at one pixel")
        let boxes = world.tiles.map { (SIMD3($0.min[0], $0.min[1], $0.min[2]), SIMD3($0.max[0], $0.max[1], $0.max[2])) }
        let low = boxes.reduce(boxes[0].0) { pointwiseMin($0, $1.0) }, high = boxes.reduce(boxes[0].1) { pointwiseMax($0, $1.1) }
        let choice = FormChoice(), scale = max(least, given == nil ? 0 : 1940)
        var seed: UInt64 = 7
        func random() -> Float { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Float(seed >> 40) / Float(1 << 24) }
        let views = given == nil ? 60 : 6
        var broken = 0, mixed = 0, open = 0
        for i in 0..<views {
            let reach = world.index.errors[1 + i % (world.depth - 1)] * scale * (0.3 + 1.5 * random()), turn = random() * 6.283
            let middle = low + (high - low) * SIMD3(random(), 1, random()), eye = middle + SIMD3(cos(turn), 0.15 + random() * 0.4, sin(turn)) * reach
            let levels = choice.wanted(world, boxes, eye: eye, scale: scale, from: nil)
            let kinds = Set(levels)
            if kinds.count > 1 { mixed += 1 }
            let result = world.cracks(levels, eye: eye, scale: scale)
            if result.open > 0 { broken += 1; if broken < 4 { print("   eye", eye, "levels", kinds.sorted(), "open edges", result.open, result.where) } }
            if kinds.count > 1 { open += world.cracks(levels, eye: eye, scale: scale, glides: false).open }
        }
        expect(broken == 0 && mixed > views / 4, "\(views) views, \(mixed) with mixed levels, none with an open edge")
        expect(open > 0, "control: the same views without the glide have \(open) open edges")
        if given == nil {
            let x: Float = 3.3, z: Float = -7.7
            let real = sin(x * 0.17) * 3 + cos(z * 0.23 + x * 0.05) * 2.5 + sin(x * 0.61 + z * 0.4) * 0.4
            expect(abs(world.height(x, z) - real) < 0.03, "height between grid points")
            expect(abs((world.depthToRock(3.25, -7.5) ?? -1) - 3.525) < 0.0001 && world.depthToRock(33, 0) == nil && world.depthToRock(.nan, 0) == nil, "depth to rock")
            expect(world.kind(-20, 0) == .soil && world.kind(20, 0) == .turf && world.normal(5, 5).y > 0.99, "kind and normal")
            expect(world.height(900, 900) == world.height(64, 64) && world.kind(48, 48) == .cliff && abs(world.height(48, 48) - (sin(Float(48) * 0.17) * 3 + cos(Float(48) * 0.23 + 2.4) * 2.5 + sin(Float(48) * 1.01) * 0.4)) < 0.01 && world.height(.nan, 0).isFinite, "answers outside the grid")
            var stack = true
            for (px, pz) in [(Float(-9.7), Float(6.2)), (0.4, 9.9), (9.9, 7.5), (-3.3, 8.1)] {
                let floor = world.surface(px, pz, near: 4.2), top = world.surface(px, pz, near: 13.7), under = world.surface(px, pz, near: 13.7, without: [1])
                if floor.height != 4 || top.height != 14 || top.kind != .wallTop || top.piece != 1 || !top.mark.contains(.walk) || under.height != world.height(px, pz) || world.surfaces(px, pz).count < 3 { stack = false; print("  ", px, pz, floor, top, under) }
            }
            expect(stack, "stacked floors: passage, wall walk, and ground after the wall breaks")
            expect(world.surfaces(12, 8).count == 1, "no floor beside the wall")
            let wall = world.tiles.firstIndex { $0.levels[0]!.ranges.count > 1 }!
            expect(world.indexCount(wall, 0, hidden: [1]) < world.indexCount(wall, 0, hidden: []), "hiding a piece removes its triangles")
            var bad = try Data(contentsOf: URL(fileURLWithPath: path))
            bad.removeLast(4000)
            try bad.write(to: URL(fileURLWithPath: path + ".cut"))
            var caught = ""
            do { _ = try FormWorld(path: path + ".cut") } catch { caught = "\(error)" }
            expect(!caught.isEmpty, "a cut file is refused: \(caught)")
            bad = try Data(contentsOf: URL(fileURLWithPath: path))
            let mark = bad.startIndex + 8, length = (0..<4).reduce(0) { $0 | Int(bad[mark + $1]) << (8 * $1) }
            bad[bad.startIndex + 12 + length + world.index.blocks.vertices + 8 * 5 + 6] ^= 1
            try bad.write(to: URL(fileURLWithPath: path + ".wrong"))
            let told = try FormWorld(path: path + ".wrong").inspect()
            expect(told.count == 1 && told[0].contains("tile numbers"), "a point with a wrong tile number is found: \(told)")
            func refused(_ file: String, _ site: (String, Bool)?) -> String? { do { _ = try FormWorld(path: file, site: site.map { (mark: $0.0, needed: $0.1) }); return nil } catch { return "\(error)" } }
            try FormSample.write(path + ".site", site: "ab12")
            expect(refused(path + ".site", ("ab12", true)) == nil && refused(path + ".site", ("ab12", false)) == nil, "a file made for this plan is accepted")
            expect(refused(path + ".site", ("ab13", true)) != nil && refused(path + ".site", ("ab13", false)) != nil, "a file made for another plan is refused: \(refused(path + ".site", ("ab13", false)) ?? "")")
            expect(refused(path, ("ab12", false)) == nil, "a file without a mark is accepted while Site has no towers")
            expect(refused(path, ("ab12", true)) != nil, "a file without a mark is refused once Site has towers: \(refused(path, ("ab12", true)) ?? "")")
            expect(refused(path, nil) == nil && refused(path + ".site", nil) == nil, "without a mark to compare, both are accepted")
        }
        if given == nil {
            let out = path + ".finer"
            try FormSample.write(out, grid: 6, finer: true)
            let finer = try FormWorld(path: out), wrong = finer.inspect(), scale = max(finer.smallestScale, 1180)
            wrong.prefix(5).forEach { print("  ", $0) }
            expect(wrong.isEmpty && finer.depth == world.depth + 1, "`lost` filled with every value and a finer first level on half the tiles: data is consistent")
            var open = 0, used = 0
            for i in 0..<24 {
                let turn = Float(i) * 1.7, reach = finer.index.errors[1 + i % 2] * scale * (0.4 + 0.07 * Float(i)), eye = SIMD3(cos(turn) * reach, 3 + reach * 0.3, sin(turn) * reach)
                let levels = choice.wanted(finer, boxes, eye: eye, scale: scale, from: nil)
                for (t, k) in levels.enumerated() { if finer.tiles[t].levels[k] == nil { open += 1000 }; if k == 0 { used += 1 } }
                open += finer.cracks(levels, eye: eye, scale: scale).open
            }
            expect(open == 0 && used > 0, "24 views of it, the finest level used \(used) times, open edges \(open)")
        }
        print(failed ? "FAILED" : "PASSED")
        exit(failed ? 1 : 0)
    }
}
