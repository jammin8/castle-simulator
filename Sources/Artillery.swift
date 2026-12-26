import Foundation

final class Artillery {
    struct Shell {
        let attacker: Bool
        let x, y, z, lands: Double
    }
    struct Impact {
        let shell: Shell
        let structure: Int?
        let destroyed: Bool
    }
    static let flight = 3.0
    static let reload = 24.0
    static let radius = 6.5
    static let towerX = [-36.65, -23.35, -6.65, 6.65, 23.35, 36.65]
    private(set) var health = [Double](repeating: 1, count: 8)
    private var shells = [Shell]()
    private var ready = [0.0, 0.0]

    func wait(_ attacker: Bool, _ time: Double) -> Double { max(0, ready[attacker ? 0 : 1] - time) }

    func fire(attacker: Bool, x: Double, y: Double, z: Double, time: Double) -> Bool {
        guard wait(attacker, time) <= 0 else { return false }
        ready[attacker ? 0 : 1] = time + Artillery.reload
        shells.append(Shell(attacker: attacker, x: x, y: y, z: z, lands: time + Artillery.flight))
        return true
    }

    func step(_ b: Battle, time: Double) -> [Impact] {
        let due = shells.filter { $0.lands <= time }
        shells.removeAll { $0.lands <= time }
        return due.map { land($0, b) }
    }

    private func land(_ s: Shell, _ b: Battle) -> Impact {
        for i in b.units.indices where b.units[i].hp > 0 {
            let u = b.units[i]
            let reach = 1 - hypot(u.x - s.x, u.z - s.z) / Artillery.radius
            if reach > 0 { b.units[i].hp = max(0, u.hp - 0.34 * reach) }
        }
        guard s.attacker, abs(s.z) <= 4 else { return Impact(shell: s, structure: nil, destroyed: false) }
        if let gate = Battle.laneX.firstIndex(where: { abs($0 - s.x) < 3.6 }) {
            b.gates[gate] = max(0, b.gates[gate] - 0.22)
            return Impact(shell: s, structure: nil, destroyed: false)
        }
        let index: Int
        if let side = Battle.breachX.firstIndex(where: { abs($0 - s.x) <= Battle.breachWidth / 2 }) {
            index = side
        } else if let tower = Artillery.towerX.firstIndex(where: { abs($0 - s.x) < 3 }) {
            index = tower + 2
        } else {
            return Impact(shell: s, structure: nil, destroyed: false)
        }
        guard health[index] > 0 else { return Impact(shell: s, structure: nil, destroyed: false) }
        health[index] = max(0, health[index] - (index < 2 ? 0.34 : 0.26))
        let destroyed = health[index] <= 0
        if destroyed && index < 2 { b.breaches[index] = true }
        return Impact(shell: s, structure: index, destroyed: destroyed)
    }
}
