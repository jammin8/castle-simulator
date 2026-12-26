import SceneKit
import simd

final class FirePart: ScenePart {
    private struct House {
        var place: FirePlace
        var thatched: Bool
        var stone: Bool
        var fuel: Float
        var dice: Float
    }

    private static var woven = false
    private static let staged = CommandLine.arguments.contains("--burn=barn")

    private var view: FireView?
    private var houses = [Int: House]()
    private let column = FireColumn()
    private var fresh = true
    private var asleep = true
    private var over = 0

    required init(_ host: PartHost) {
        super.init(host)
        guard !FirePart.woven else { return }
        FirePart.woven = true
        Lens.weavers.append((source: FireView.shader, weave: FireView.join))
    }

    override func prepare() {
        view = FireView(eye: host.eye)
        var low = Float.greatestFiniteMagnitude
        for b in Site.buildings where !Outworks.absent.contains(b.id) {
            let x = Float(b.at.x), z = Float(b.at.z), y = host.ground(x, z)
            low = min(low, y)
            houses[b.id] = House(
                place: FirePlace(group: b.id + 1, at: SIMD3(x, y, z), heading: Float(b.heading), size: SIMD3(Float(b.width), Float(b.height), Float(b.depth))),
                thatched: b.thatched, stone: b.fabric == .stone || b.fabric == .stoneAndTimber, fuel: Float(b.fuel), dice: FireHouse.chance(b.id * 97 + 13))
        }
        column.origin = SIMD3(Float(Site.west) - 6, low - 6, Float(Site.north) - 5)
    }

    override func attach() {
        view?.enter(host.scene)
        view?.rest()
    }

    override func reset(_ m: Moment) {
        view?.reset()
        column.clear()
        fresh = true
        asleep = true
    }

    override func update(_ m: Moment) {
        guard let view else { return }
        let burning = m.stage.places.filter { $0.fire > 0.02 && houses[$0.id] != nil }
        over = burning.isEmpty && column.idle ? over + 1 : 0
        if over > 240 {
            if !asleep { view.reset() }
            asleep = true
            view.rest()
            return
        }
        asleep = false
        view.viewport = host.viewport()
        view.quality = Double(m.quality)
        var input = FireInput()
        input.rain = Float(m.sky.rain)
        input.moonlight = Float(m.sky.moonlight)
        input.flash = Float(m.sky.flash)
        for p in burning {
            guard let house = houses[p.id] else { continue }
            input.places.append(house.place)
            FireHouse.cells(
                house.place, thatched: house.thatched, stone: house.stone, fuel: house.fuel, dice: house.dice, fire: Float(min(1, p.fire)), standing: Float(min(1, max(0, p.standing))),
                time: Float((FirePart.staged ? m.wall : m.time).truncatingRemainder(dividingBy: 3600)), &input.cells)
        }
        let sources = burning.map { p in
            let house = houses[p.id]!
            return (place: house.place, power: Float(min(1, p.fire)) * (0.4 + 0.6 * house.fuel) * house.place.size.x * house.place.size.z / 162)
        }
        if fresh {
            let old = burning.map { Float($0.fire) + 3 * Float(1 - $0.standing) }.max() ?? 0
            if old > 0.3 { column.ahead(sources, min(60, old * 60)) }
        }
        fresh = false
        column.advance(sources, FirePart.staged ? 1.0 / 30 : Float(min(0.25, max(0, m.dt))))
        input.smoke = column.smoke
        view.update(input, time: FirePart.staged ? m.wall : m.time, queue: host.queue)
    }
}
