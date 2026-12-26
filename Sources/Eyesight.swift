import Foundation
import simd

enum Eyesight {
  typealias Veil = (SIMD3<Double>, SIMD3<Double>) -> Double

  struct Thing {
    var wide: Double
    var high: Double
    var tone: Double
    var part: Double
    var moving = false

    static let man = Thing(wide: 0.5, high: 1.75, tone: 0.05, part: 0.5)
    static let walker = Thing(wide: 0.5, high: 1.75, tone: 0.05, part: 0.5, moving: true)
    static let company = Thing(wide: 24, high: 1.7, tone: 0.05, part: 1.7)
    static let engine = Thing(wide: 5, high: 9, tone: 0.08, part: 1.0)
    static let wall = Thing(wide: 60, high: 10, tone: 0.16, part: 2.0)
    static let tower = Thing(wide: 9, high: 22, tone: 0.16, part: 2.0)
    static let tree = Thing(wide: 5, high: 14, tone: 0.03, part: 5.0)
    static let ridge = Thing(wide: 800, high: 200, tone: 0.03, part: 60)
  }

  struct Look {
    var contrast = 0.0
    var detail = 0.0
    var body = 0.0
  }

  static let field = 2.5
  static let motion = 1.5
  static let lampLimit = 2e-7
  static let glass = 48.0
  static let moon = 0.25
  static let starlight = 0.0015

  static func luminance(_ lux: Double, _ tone: Double) -> Double { lux * tone / .pi }

  static func fire(_ candela: Double, _ metres: Double) -> Double { candela / max(0.25, metres * metres) }

  static func ground(_ units: Double) -> Double { units * LightScale.luxPerSceneUnit }

  static func zoom(_ fieldOfView: Double) -> Double { tan(glass * .pi / 360) / tan(max(0.5, fieldOfView) * .pi / 360) }

  static func cycles(_ luminance: Double) -> Double {
    17.25 * atan(1.4 * log10(min(3000, max(1e-5, luminance))) + 0.35) + 25.72
  }

  static func smallest(_ luminance: Double) -> Double { .pi / 360 / cycles(luminance) }

  static func threshold(_ area: Double, _ luminance: Double) -> Double {
    let light = min(3000, max(1e-5, luminance)), x = pow(light, -0.25)
    let point = max(0, 5.949e-8 * x * x - 2.389e-7 * x + 2.459e-7).squareRoot() + 4.120e-4 * x - 4.225e-4
    let broad = max(0, 9.606e-6 * x * x - 4.112e-5 * x + 5.019e-5).squareRoot() + 4.837e-3 * x - 4.884e-3
    let bend = light < 0.193 ? 0.6 : light < 3.4 ? 0.8861 + 0.4 * log10(light) : 1.146 - 0.0885 * log10(light)
    return pow(pow(point * point / max(1e-12, area), bend) + pow(broad, bend), 1 / bend)
  }

  static func clearness(_ from: SIMD3<Double>, _ to: SIMD3<Double>, air: Veil = HazeLaw.depth, through veils: [Veil] = []) -> Double {
    exp(-veils.reduce(max(0, air(from, to))) { $0 + max(0, $1(from, to)) })
  }

  static func clearness(_ metres: Double) -> Double { exp(-HazeLaw.extinction * metres) }

  static func ease(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
  }

  static func difference(_ thing: Thing, light: Double, behind: Double) -> Double {
    abs(luminance(light, thing.tone) - behind) / max(1e-5, behind)
  }

  static func margin(_ thing: Thing, light: Double, behind: Double, metres: Double, clear: Double, zoom: Double = 1) -> Double {
    let far = max(0.5, metres) / max(0.1, zoom)
    let left = difference(thing, light: light, behind: behind) * clear * (thing.moving ? motion : 1)
    return left / (field * threshold(thing.wide * thing.high / (far * far), behind))
  }

  static func parts(_ size: Double, luminance: Double, metres: Double, zoom: Double = 1) -> Double {
    size * max(0.1, zoom) / max(0.5, metres) / (2 * smallest(luminance))
  }

  static func look(_ thing: Thing, light: Double, behind: Double, metres: Double, clear: Double, zoom: Double = 1, known: Double = 1) -> Look {
    let margin = margin(thing, light: light, behind: behind, metres: metres, clear: clear, zoom: zoom)
    let seen = max(behind, luminance(light, thing.tone))
    return Look(
      contrast: margin,
      detail: ease(1, 2, parts(thing.part, luminance: seen, metres: metres, zoom: zoom)) * ease(1, 2, margin) * min(1, max(0, known)),
      body: ease(0.5, 1, margin))
  }

  static func reach(_ thing: Thing, light: Double, behind: Double, extinction: Double, zoom: Double = 1) -> (body: Double, shape: Double) {
    let seen = max(behind, luminance(light, thing.tone))
    let body = far { margin(thing, light: light, behind: behind, metres: $0, clear: exp(-extinction * $0), zoom: zoom) >= 1 }
    return (body, min(body, thing.part * zoom / (2 * smallest(seen))))
  }

  static func lamp(_ candela: Double, metres: Double, clear: Double) -> Double {
    candela * clear / max(0.25, metres * metres) / lampLimit
  }

  static func reach(lamp candela: Double, extinction: Double) -> Double {
    far { lamp(candela, metres: $0, clear: exp(-extinction * $0)) >= 1 }
  }

  static func pixels(_ luminance: Double, tall: Double) -> Double {
    2 * smallest(luminance) * tall / (2 * tan(glass * .pi / 360))
  }

  private static func far(_ holds: (Double) -> Bool) -> Double {
    var near = 0.5, wide = 60_000.0
    guard holds(near) else { return 0 }
    for _ in 0..<48 {
      let middle = (near * wide).squareRoot()
      if holds(middle) { near = middle } else { wide = middle }
    }
    return near
  }
}
