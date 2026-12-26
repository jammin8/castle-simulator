import Foundation
import simd

enum SkyCycle { static let airTone = SIMD3(0.022, 0.026, 0.032) }

@main enum EyesightCheck {
  static func main() {
    var bad = 0
    func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { bad += 1 } }
    func l(_ lux: Double, _ tone: Double) -> Double { Eyesight.luminance(lux, tone) }
    let lights = [("full moon", 0.25), ("half moon", 0.025), ("stars", 0.0015)]
    let table: [(String, Double, Double, [Double])] = [("snow or sky", 0.8, 0.8, [300, 150, 100]), ("grass", 0.1, 0.5, [150, 75, 30]), ("ploughed", 0.06, 0.3, [100, 50, 15])]
    print("army table, man in khaki: measured / worked out, metres")
    var spread = 0.0, n = 0.0
    for (name, tone, contrast, yards) in table {
      for ((light, lux), yard) in zip(lights, yards) {
        let man = Eyesight.Thing(wide: 0.5, high: 1.75, tone: tone * (1 - contrast), part: 0.5)
        let got = Eyesight.reach(man, light: lux, behind: l(lux, tone), extinction: 0.0002).shape
        print(String(format: "  %@ %@ %.0f / %.0f", name, light, yard * 0.9144, got))
        spread += abs(log2(max(1, got) / (yard * 0.9144))); n += 1
      }
    }
    print(String(format: "mean difference factor %.2f", exp2(spread / n)))
    check("agrees with the army table within a factor 1.5 on average", exp2(spread / n) < 1.5)
    let rows: [(String, Double)] = [("clear 20 km", 3.912 / 20000), ("our dry night 4 km", 3.912 / 4000), ("rain 0.3", 3.912 / (4000 - 3000 * pow(0.3, 0.7))), ("full rain 1 km", 3.912 / 1000), ("mist bank 0.02/m", 0.02)]
    let scenes: [(String, Double, Double)] = [("moon", 0.25, 0.10), ("stars", 0.0015, 0.10), ("fire 5 m", Eyesight.fire(80, 5), 0.10)]
    let things: [(String, Eyesight.Thing)] = [("man", .man), ("walker", .walker), ("company", .company), ("engine", .engine), ("wall", .wall), ("tree", .tree), ("tower", .tower)]
    for (air, sigma) in rows {
      print("--", air)
      for (light, lux, tone) in scenes {
        let line = things.map { name, thing -> String in
          let r = Eyesight.reach(thing, light: lux, behind: l(lux, tone), extinction: sigma)
          return String(format: "%@ %.0f/%.0f", name, r.body, r.shape)
        }
        print("  \(light):", line.joined(separator: "  "))
      }
      for (sky, glow) in [("moon sky", 0.01), ("star sky", 0.0004)] {
        let line = ([("ridge", .ridge)] + things.filter { $0.0 != "walker" }).map { name, thing -> String in
          let r = Eyesight.reach(thing, light: 0, behind: glow, extinction: sigma)
          return String(format: "%@ %.0f/%.0f", name, r.body, r.shape)
        }
        print("  against \(sky):", line.joined(separator: "  "))
      }
      print("  lights:", [1.0, 10, 80, 250, 1500].map { String(format: "%.0f cd %.0f m", $0, Eyesight.reach(lamp: $0, extinction: sigma)) }.joined(separator: "  "))
    }
    print("smallest useful size on a picture 1964 pixels tall")
    for (name, b) in [("fire 2 m", l(20, 0.2)), ("fire 5 m", l(3.2, 0.1)), ("moon, pale stone", l(0.25, 0.3)), ("moon, grass", l(0.25, 0.1)), ("moon, wet earth", l(0.25, 0.04)), ("half moon, grass", l(0.025, 0.1)), ("stars, grass", l(0.0015, 0.1))] {
      print(String(format: "  %@ %.5f cd/m2: %.1f arc minutes, %.1f pixels a pair", name, b, Eyesight.smallest(b) * 10800 / .pi, Eyesight.pixels(b, tall: 1964)))
    }
    var last = Double.infinity, fine = true, still = true, before = Eyesight.Look(contrast: 0, detail: 1, body: 1), order = true
    for k in 0..<800 { let v = Eyesight.smallest(pow(10, -5 + Double(k) / 100)); fine = fine && v <= last; last = v }
    check("more light never blurs", fine)
    for k in 0..<20000 {
      let d = 5 + Double(k) * 0.1, look = Eyesight.look(.company, light: 0.25, behind: l(0.25, 0.1), metres: d, clear: exp(-0.004 * d))
      if k > 0 { still = still && abs(look.body - before.body) < 0.01 && abs(look.detail - before.detail) < 0.01 }
      order = order && look.detail <= look.body + 1e-9
      before = look
    }
    check("nothing jumps along the way", still)
    check("detail always goes before the thing", order)
    let a = Eyesight.reach(.man, light: 0.25, behind: l(0.25, 0.1), extinction: 0.0002), z = Eyesight.reach(.man, light: 0.25, behind: l(0.25, 0.1), extinction: 0.0002, zoom: 3)
    let from = SIMD3(0.0, 2, 0), to = SIMD3(600.0, 2, 0)
    check("air and veils add up once", abs(Eyesight.clearness(from, to, air: { _, _ in 0.5 }, through: [{ _, _ in 0.25 }]) - exp(-0.75)) < 1e-9)
    check("alone it is the haze of the game", abs(Eyesight.clearness(from, to) - HazeLaw.clearness(from, to)) < 1e-9)
    let dim = Eyesight.look(.man, light: 0.25, behind: l(0.25, 0.1), metres: 60, clear: 1, zoom: 8, known: 0), plain = Eyesight.look(.man, light: 0.25, behind: l(0.25, 0.1), metres: 60, clear: 1, zoom: 8)
    check("not made out: no detail at any zoom, the body stays", dim.detail == 0 && plain.detail > 0.9 && dim.body == plain.body && dim.body > 0.9)
    check("zoom shows more", z.shape > a.shape * 2 && z.shape <= a.shape * 3.01)
    check("the lab limit is the published one", abs(Eyesight.threshold(1e9, 0.01) - 0.0144) < 0.0003)
    check("bare field of view is zoom one", abs(Eyesight.zoom(48) - 1) < 1e-9)
    let begin = DispatchTime.now().uptimeNanoseconds
    var sum = 0.0
    for k in 0..<100_000 { sum += Eyesight.look(.man, light: 0.2, behind: 0.006, metres: Double(k % 900) + 1, clear: 0.7).body }
    print(String(format: "one look %.0f ns", Double(DispatchTime.now().uptimeNanoseconds - begin) / 100_000), sum > 0)
    exit(bad == 0 ? 0 : 1)
  }
}
