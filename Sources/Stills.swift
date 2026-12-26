import SceneKit
import simd

enum Stills {
    static func people(_ field: Field, _ stage: Stage, _ soldiers: [Crowd.Soldier]) -> [(name: String, pose: CameraPose)] {
        let sides = Dictionary(stage.figures.map { ($0.id, $0.attacker) }, uniquingKeysWith: { a, _ in a })
        let rams = stage.figures.filter { $0.shown && $0.job == .ram }.map { SIMD2(Float($0.x), Float($0.z)) } + stage.engines.map { SIMD2(Float($0.at.x), Float($0.at.z)) }
        let away: UInt16 = 4 | 8 | 16
        let men = soldiers.filter { s in
            s.scale > 0 && s.flags & 2 != 0 && s.flags & away == 0 && abs(Double(s.y) - Double(groundHeight(s.x, s.z))) < 1 && sides[Int(s.company)] != nil
                && !rams.contains { simd_distance($0, SIMD2(s.x, s.z)) < 12 }
        }
        guard !men.isEmpty else { return [] }
        var out = [(name: String, pose: CameraPose)]()
        if let pose = melee(field, men, soldiers, sides) { out.append(("melee", pose)) }
        if let pose = face(field, men) { out.append(("face", pose)) }
        return out
    }

    static func beasts(_ field: Field, _ poses: [Beasts.Pose]) -> [(name: String, pose: CameraPose)] {
        let sizes: [(Beasts.Kind, String, Double, Double, Float, Float)] = [
            (.troll, "troll", 9, 2.2, 1.6, 1.7), (.warden, "warden", 24, 5.5, 3, 4.5), (.dragon, "dragon", 42, 0, 7, 9), (.herald, "herald", 24, 0, 4, 5), (.eagle, "eagle", 17, 0, 3, 4),
        ]
        return sizes.compactMap { kind, name, reach, up, thick, half in
            let live = poses.filter { $0.kind == kind && $0.visible && $0.act != .away && $0.act != .gone }
            var best: (pose: CameraPose, sky: Int)?, tried = 0
            for far in [reach, reach * 1.35] {
                for p in live {
                    let base = up > 0 ? Double(groundHeight(Float(p.position.x), Float(p.position.z))) : Double(p.position.y)
                    for pitch in up > 0 ? [0.12, 0.3, 0.02] : [-0.3, -0.15, -0.5, -0.05, 0.15] {
                        for turn in [0.7, -0.7, 1.4, -1.4, 0.2, 2.4, -2.4, 3.1] {
                            let pose = CameraPose(x: Double(p.position.x), z: Double(p.position.z), rise: base + up, angle: Double(p.yaw) + turn, pitch: pitch, distance: far)
                            guard tried < 60, clear(field, pose, thick: thick, half: half) else { continue }
                            if up > 0 { return (name, pose) }
                            tried += 1
                            let sky = open(field, pose, half: half)
                            if sky > best?.sky ?? -1 { best = (pose, sky) }
                            if sky == Self.spots.count { return (name, pose) }
                        }
                    }
                }
            }
            if let best {
                print("\(name): \(best.sky) of \(Self.spots.count) points before the sky")
                return (name, best.pose)
            }
            print("no clear view of a \(name): \(live.count) about")
            return nil
        }
    }

    private static let spots: [(Float, Float)] = [(0, 0), (0, 0.9), (0, -0.7), (0.9, 0), (-0.9, 0), (0.6, 0.6), (-0.6, 0.6)]

    private static func open(_ field: Field, _ pose: CameraPose, half: Float) -> Int {
        let e = pose.eye, eye = SIMD3<Float>(Float(e.x), Float(e.y), Float(e.z)), aim = SIMD3(Float(pose.x), Float(pose.rise), Float(pose.z))
        let ray = simd_normalize(aim - eye), side = simd_normalize(simd_cross(ray, SIMD3(0, 1, 0))), up = simd_cross(side, ray)
        return spots.reduce(0) { sum, spot in
            let goal = aim + side * (spot.0 * half) + up * (spot.1 * half), way = simd_normalize(goal - eye)
            return sum + (hit(field, goal + way * half * 2, goal + way * 700) ? 0 : 1)
        }
    }

    private static func clear(_ field: Field, _ pose: CameraPose, thick: Float, half: Float) -> Bool {
        let e = pose.eye, eye = SIMD3<Float>(Float(e.x), Float(e.y), Float(e.z)), aim = SIMD3(Float(pose.x), Float(pose.rise), Float(pose.z))
        guard field.cameraFloor(e.x, e.z) <= e.y else { return false }
        let ray = simd_normalize(aim - eye), side = simd_normalize(simd_cross(ray, SIMD3(0, 1, 0))), up = simd_cross(side, ray)
        for (x, y) in spots {
            let goal = aim + side * (x * half) + up * (y * half), way = simd_normalize(goal - eye)
            if hit(field, eye, goal - way * thick) { return false }
        }
        return ![side, -side, up, -ray].contains { hit(field, eye, eye + $0 * 1.5) }
    }

    private static func hit(_ field: Field, _ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Bool {
        !field.world.rootNode.hitTestWithSegment(from: SCNVector3(a), to: SCNVector3(b), options: [SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.any.rawValue, SCNHitTestOption.backFaceCulling.rawValue: false]).isEmpty
    }

    private static func melee(_ field: Field, _ men: [Crowd.Soldier], _ all: [Crowd.Soldier], _ sides: [Int: Bool]) -> CameraPose? {
        struct Clash { var at: SIMD3<Float>, line: Double, worth: Int, lit = false }
        let host = men.filter { sides[Int($0.company)] == true }, guards = men.filter { sides[Int($0.company)] == false }
        func place(_ s: Crowd.Soldier) -> SIMD3<Float> { SIMD3(s.x, s.y, s.z) }
        func near(_ list: [Crowd.Soldier], _ at: SIMD3<Float>, _ reach: Float) -> Int { list.reduce(0) { $0 + (simd_distance(place($1), at) < reach ? 1 : 0) } }
        func foe(_ s: Crowd.Soldier) -> Crowd.Soldier? {
            guard s.opponentIndex >= 0, Int(s.opponentIndex) < all.count, (4...9).contains(s.action) else { return nil }
            let o = all[Int(s.opponentIndex)]
            return sides[Int(o.company)] != sides[Int(s.company)] && o.scale > 0 && simd_distance(place(s), place(o)) < 2.6 ? o : nil
        }
        let busy = men.filter { foe($0) != nil }, busyHost = busy.filter { sides[Int($0.company)] == true }, busyGuards = busy.filter { sides[Int($0.company)] == false }
        let idle = host.filter { a in foe(a) == nil && guards.contains { simd_distance(place(a), place($0)) < 2.6 } }
        print("melee:", busyHost.count, "and", busyGuards.count, "fighting,", idle.count, "attackers beside an enemy without a fight, companies", Set(idle.map(\.company)).sorted())
        var found = [Clash]()
        for a in busy {
            guard let b = foe(a) else { continue }
            let at = (place(a) + place(b)) / 2, way = place(b) - place(a)
            guard !found.contains(where: { simd_distance($0.at, at) < 2.5 }) else { continue }
            let pairs = min(near(busyHost, at, 5), near(busyGuards, at, 5))
            found.append(Clash(at: at, line: Double(atan2(way.x, way.z)), worth: pairs))
        }
        guard !found.isEmpty else {
            print("no melee: nobody is fighting within 2.6 m")
            return nil
        }
        found.sort { $0.worth > $1.worth }
        let flames = FlameField.shared.offered("sky")
        for i in found.indices.prefix(40) {
            let head = found[i].at + SIMD3(0, 1.6, 0)
            found[i].lit = flames.contains { simd_distance($0.place, head) < 8 } || !hit(field, head, head + LightScale.moonDirection * 80)
        }
        found.sort { ($0.lit ? 1 : 0, $0.worth) > ($1.lit ? 1 : 0, $1.worth) }
        for reach in [5.5, 7.5, 10] {
            for pitch in [0.08, 0.2, 0.36] {
                for c in found.prefix(12) {
                    for turn in turns(around: c.line + .pi / 2) {
                        let pose = CameraPose(x: Double(c.at.x), z: Double(c.at.z), rise: Double(c.at.y) + 1.2, angle: turn, pitch: pitch, distance: reach)
                        if free(field, pose, men, lane: 0.35, short: 2.2) {
                            print("melee", c.worth, "fighting a side, camera", reach, "m away,", c.lit ? "in light" : "in shade")
                            return pose
                        }
                    }
                }
            }
        }
        print("no clear view of a melee:", found.count, "places")
        return nil
    }

    private static func face(_ field: Field, _ men: [Crowd.Soldier]) -> CameraPose? {
        let flames = FlameField.shared.offered("sky")
        func light(_ s: Crowd.Soldier) -> Float {
            let head = SIMD3(s.x, s.y + 1.6 * s.scale, s.z), front = SIMD3(sin(s.heading), 0, cos(s.heading))
            return flames.reduce(max(0, simd_dot(front, LightScale.moonDirection)) * 0.05) { sum, f in
                let way = f.place - head, far = simd_length(way)
                return far < f.reach ? sum + max(0, simd_dot(front, way / max(far, 0.1))) * f.tone.max() / (far * far + 2) : sum
            }
        }
        let best = men.map { ($0, light($0)) }.sorted { $0.1 > $1.1 }.prefix(160)
        for reach in [2.6, 3.4] {
            for (s, _) in best {
                for lean in [0.45, -0.45, 0.15, 0.8, -0.8] {
                    let pose = CameraPose(x: Double(s.x), z: Double(s.z), rise: Double(s.y + 1.62 * s.scale), angle: Double(s.heading) + lean, pitch: 0.04, distance: reach)
                    if free(field, pose, men, lane: 0.45, short: 0.7) { return pose }
                }
            }
        }
        return nil
    }

    private static func turns(around first: Double) -> [Double] {
        [0, 0.4, -0.4, 0.8, -0.8, 1.2, -1.2, 1.7, -1.7, 2.3, -2.3, 3.1].map { first + $0 }
    }

    private static func free(_ field: Field, _ pose: CameraPose, _ men: [Crowd.Soldier], lane: Float, short: Float) -> Bool {
        let e = pose.eye, eye = SIMD3<Float>(Float(e.x), Float(e.y), Float(e.z)), aim = SIMD3(Float(pose.x), Float(pose.rise), Float(pose.z))
        guard field.cameraFloor(e.x, e.z) <= e.y else { return false }
        let way = aim - eye, far = simd_length(way), ray = way / far
        for s in men {
            let foot = SIMD3(s.x, s.y, s.z)
            guard simd_distance(SIMD2(foot.x, foot.z), SIMD2(eye.x, eye.z)) > (eye.y - foot.y > 3.2 ? 0 : 1.7) else { return false }
            let along = simd_dot(SIMD3(s.x, s.y + 1.3, s.z) - eye, ray)
            guard along > 0, along < far - short else { continue }
            let p = eye + ray * along
            if hypot(p.x - s.x, p.z - s.z) < lane, p.y - s.y < 2.3 { return false }
        }
        let side = simd_normalize(simd_cross(ray, SIMD3(0, 1, 0))), up = simd_cross(side, ray)
        for (x, y) in [(0, 0), (0.5, 0), (-0.5, 0), (0, 0.32), (0, -0.25), (0.35, 0.22), (-0.35, 0.22)] as [(Float, Float)] {
            let goal = eye + (ray + side * x + up * y) * (x == 0 && y == 0 ? far - short : min(3, far * 0.6))
            if hit(field, eye, goal) { return false }
        }
        for way in [side, -side, up, -ray, simd_normalize(side + ray), simd_normalize(ray - side)] where hit(field, eye, eye + way * 1.5) { return false }
        return true
    }
}
