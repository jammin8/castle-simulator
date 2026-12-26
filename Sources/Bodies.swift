struct Bodies {
    struct Size: Codable, Equatable, Sendable {
        var name: String
        var warden: Bool
        var height: Double
        var stoop: Double
        var width: Double
        var radius: Double
        var mass: Double
        var gapWide: Double
        var gapHigh: Double

        func fits(wide: Double, high: Double) -> Bool { !warden && wide >= gapWide && high >= gapHigh }
        func stands(high: Double) -> Bool { high >= height + 0.1 }
        func breach(wide: Double) -> Bool { wide >= gapWide }
    }

    static let all: [Size] = [
        Size(name: "hauler", warden: false, height: 4.2, stoop: 3.5, width: 2.6, radius: 1.3, mass: 3300, gapWide: 3.0, gapHigh: 3.7),
        Size(name: "breaker", warden: false, height: 4.5, stoop: 3.6, width: 2.5, radius: 1.25, mass: 3500, gapWide: 3.0, gapHigh: 3.7),
        Size(name: "quarrier", warden: false, height: 4.0, stoop: 3.4, width: 2.6, radius: 1.3, mass: 3100, gapWide: 3.0, gapHigh: 3.7),
        Size(name: "elder", warden: false, height: 4.6, stoop: 3.6, width: 2.6, radius: 1.3, mass: 4300, gapWide: 3.0, gapHigh: 3.7),
        Size(name: "oak", warden: true, height: 10.4, stoop: 10.4, width: 6.4, radius: 3.2, mass: 19000, gapWide: 7, gapHigh: 99),
        Size(name: "yew", warden: true, height: 8.2, stoop: 8.2, width: 6.0, radius: 3.0, mass: 16000, gapWide: 7, gapHigh: 99),
        Size(name: "pine", warden: true, height: 12.6, stoop: 12.6, width: 5.6, radius: 2.8, mass: 17000, gapWide: 7, gapHigh: 99)
    ]
}
