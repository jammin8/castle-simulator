import Foundation

extension Battle {
    func readiness(_ u: Unit) -> Double {
        1 - 0.23 * u.fatigue
    }

    func canShoot(_ u: Unit, at enemy: Unit) -> Bool {
        guard u.kind == 1, u.ammo > 0 else {return false}
        let lit = abs(enemy.z) < 9 && Battle.laneX.contains {abs(enemy.x - $0) < 9}
        let sight = (lit ? 23.0 : 20.0) - u.fatigue * 2 + (u.rallied > 0 ? 1.5 : 0)
        return hypot(enemy.x-u.x,enemy.z-u.z) <= sight
    }

    func expendArrow(_ index: Int) -> Bool {
        let u = units[index]
        guard u.ammo > 0, u.reload <= 0 else {return false}
        units[index].ammo -= 1
        units[index].reload = 3 + 0.8 * u.fatigue
        units[index].lastShot = Battle.duration - remaining
        return true
    }

    func recoverTroops() {
        for i in units.indices where units[i].hp > 0 {
            let u = units[i]
            let exertion = u.target != nil ? 0.007 : (u.attacker && u.z > 6 ? 0.003 : -0.014)
            units[i].fatigue = min(1,max(0,u.fatigue + (u.rallied > 0 ? -0.024 : exertion) / 60))
            units[i].reload = max(0,u.reload - 1.0 / 60)
        }
    }
}
