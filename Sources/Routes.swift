import Foundation

enum Routes {
    static let bends: [(from: Int, to: Int, points: [Site.Spot])] = [
        (0, 4, [Site.Spot(0, 78), Site.Spot(5, 76), Site.Spot(46, 35), Site.Spot(67, 35), Site.Spot(78, 26)]),
        (0, 5, [Site.Spot(0, 78), Site.Spot(-3, 76), Site.Spot(-19, 76), Site.Spot(-71, 24), Site.Spot(-70, 23), Site.Spot(-80, 12)]),
        (1, 5, [Site.Spot(-30, 30), Site.Spot(-33, 30), Site.Spot(-48, 15), Site.Spot(-77, 15), Site.Spot(-80, 12)]),
        (3, 4, [Site.Spot(30, 30), Site.Spot(47, 30), Site.Spot(51, 26), Site.Spot(78, 26)]),
        (5, 6, [Site.Spot(-80, 12), Site.Spot(-87, 5), Site.Spot(-87, -7), Site.Spot(-84, -17), Site.Spot(-84, -34)]),
        (6, 7, [Site.Spot(-84, -34), Site.Spot(-84, -60), Site.Spot(-78, -66), Site.Spot(-78, -88)]),
        (7, 10, [Site.Spot(-78, -88), Site.Spot(-67, -94), Site.Spot(-58, -94), Site.Spot(-46, -104), Site.Spot(-40, -104), Site.Spot(-35, -109), Site.Spot(-27, -111), Site.Spot(-20, -118), Site.Spot(-5, -119), Site.Spot(8, -132)]),
        (4, 8, [Site.Spot(78, 26), Site.Spot(78, -29), Site.Spot(80, -34)]),
        (8, 9, [Site.Spot(80, -34), Site.Spot(82, -92)]),
        (9, 10, [Site.Spot(82, -92), Site.Spot(75, -94), Site.Spot(64, -105), Site.Spot(61, -105), Site.Spot(52, -111), Site.Spot(48, -111), Site.Spot(41, -118), Site.Spot(35, -119), Site.Spot(19, -132), Site.Spot(8, -132)]),
        (5, 19, [Site.Spot(-80, 12), Site.Spot(-89, 3), Site.Spot(-92, 3), Site.Spot(-99, 8), Site.Spot(-104, 2), Site.Spot(-105, -4), Site.Spot(-111, -4), Site.Spot(-110, -6), Site.Spot(-113, -8), Site.Spot(-113, -17), Site.Spot(-117, -16), Site.Spot(-117, -19), Site.Spot(-119, -18), Site.Spot(-128, -28)]),
        (19, 6, [Site.Spot(-128, -28), Site.Spot(-119, -18), Site.Spot(-117, -19), Site.Spot(-117, -16), Site.Spot(-113, -17), Site.Spot(-113, -13), Site.Spot(-105, -9), Site.Spot(-102, -15), Site.Spot(-98, -18), Site.Spot(-94, -18), Site.Spot(-84, -28), Site.Spot(-84, -34)]),
        (19, 20, [Site.Spot(-128, -28), Site.Spot(-130, -85), Site.Spot(-129, -95), Site.Spot(-125, -99), Site.Spot(-125, -106), Site.Spot(-121, -110), Site.Spot(-122, -118)]),
        (20, 7, [Site.Spot(-122, -118), Site.Spot(-119, -121), Site.Spot(-114, -122), Site.Spot(-85, -122), Site.Spot(-83, -124), Site.Spot(-63, -122), Site.Spot(-62, -119), Site.Spot(-48, -119), Site.Spot(-48, -112), Site.Spot(-56, -104), Site.Spot(-66, -96), Site.Spot(-70, -96), Site.Spot(-78, -88)]),
        (20, 10, [Site.Spot(-122, -118), Site.Spot(-116, -124), Site.Spot(-105, -124), Site.Spot(-103, -126), Site.Spot(-56, -127), Site.Spot(-51, -130), Site.Spot(-22, -131), Site.Spot(-16, -134), Site.Spot(8, -132)]),
        (4, 21, [Site.Spot(78, 26), Site.Spot(78, -29), Site.Spot(80, -41), Site.Spot(81, -43), Site.Spot(85, -44), Site.Spot(90, -53), Site.Spot(90, -60), Site.Spot(95, -68), Site.Spot(95, -79), Site.Spot(97, -85), Site.Spot(100, -82), Site.Spot(107, -81), Site.Spot(109, -76), Site.Spot(112, -74), Site.Spot(115, -75), Site.Spot(114, -70), Site.Spot(120, -71), Site.Spot(119, -69), Site.Spot(128, -62)]),
        (21, 9, [Site.Spot(128, -62), Site.Spot(119, -69), Site.Spot(120, -71), Site.Spot(114, -70), Site.Spot(115, -75), Site.Spot(112, -74), Site.Spot(109, -76), Site.Spot(107, -81), Site.Spot(100, -82), Site.Spot(89, -96), Site.Spot(84, -96), Site.Spot(82, -92)]),
        (6, 11, [Site.Spot(-84, -34), Site.Spot(-69, -34), Site.Spot(-67, -31), Site.Spot(-65, -32), Site.Spot(-65, -29), Site.Spot(-56, -36)]),
        (8, 13, [Site.Spot(80, -34), Site.Spot(64, -32), Site.Spot(58, -32), Site.Spot(56, -34)]),
        (10, 16, [Site.Spot(8, -132), Site.Spot(8, -103)]),
    ]
}

func groundRoute(from: Int, to: Int) -> [Site.Spot] {
    let a = Site.zones[from].at, b = Site.zones[to].at
    let inner = Site.zones[from].inside != Site.zones[to].inside
    func whole(_ points: [Site.Spot], _ start: Int, _ end: Int) -> [Site.Spot] {
        var line = points
        if line.isEmpty { return line }
        line[0] = Site.zones[start].at
        if inner, let path = Site.paths.first(where: { $0.from == start && $0.to == end }), let gate = path.gate {
            line.append(Site.gates[gate].at)
            line.append(Site.zones[end].at)
        } else {
            line[line.count - 1] = Site.zones[end].at
        }
        return line
    }
    if let bend = Routes.bends.first(where: { $0.from == from && $0.to == to }) { return whole(bend.points, from, to) }
    if let bend = Routes.bends.first(where: { $0.from == to && $0.to == from }) { return whole(bend.points, to, from).reversed() }
    let paths = Site.paths.filter { ($0.from == from && $0.to == to) || ($0.from == to && $0.to == from) }
    if let gate = paths.first?.gate { return [a, Site.gates[gate].at, b] }
    return [a, b]
}
