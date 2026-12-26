import Foundation

@main struct MistCheck {
  static func must(_ right: Bool, _ text: @autoclosure () -> String) {
    if !right { print("FAILED:", text()); exit(1) }
  }
  static func ground(_ x: Float, _ z: Float) -> Float {
    if abs(x) < 47, z > -45, z < 76 { return 0 }
    let side = max(0, abs(x) - 60) * 0.6, bed: Float = z > 100 ? -4 : 0
    return min(120, side) + bed + (z < -60 ? min(60, (-60 - z) * 0.35) : 0)
  }
  static func field(_ seed: UInt64) -> MistField {
    MistField(seed: seed, land: .init(ground: ground, water: { x, z in SIMD4(abs(z - 130 - 6 * sin(x / 30)), 0, z > 90 ? 0.8 : 0.1, 0.3) }))
  }
  static let air = MistField.Air(wind: SIMD2(2.2, 0.8), gust: 0.2, fog: 0.6, bank: 0.65, wetness: 0.5, rain: 0, temperature: 5, base: 160)

  static func main() {
    let one = field(7), two = field(7), other = field(8)
    one.advance(to: 300) { _ in air }
    for t in stride(from: 1.0, through: 300, by: 1) { two.advance(to: t) { _ in air } }
    other.advance(to: 300) { _ in air }
    must(one.mist == two.mist && one.height == two.height && one.scarf == two.scarf, "same night, same mist, however it is stepped")
    must(one.mist != other.mist, "another night, another mist")
    var least: Float = 1, most: Float = 0, jump: Float = 0, old = one.sheet
    for t in stride(from: 300.5, through: 1500, by: 0.5) {
      one.advance(to: t) { _ in air }
      let s = one.sheet
      for k in stride(from: 0, to: MistField.count, by: 7) {
        must(s.mist[k].isFinite && s.height[k].isFinite && s.scarf[k].isFinite, "finite")
        must(s.mist[k] >= 0 && s.mist[k] <= 1.151 * s.height[k] && s.height[k] <= 26.001, "inside its limits: cell \(k % MistField.wide), \(k / MistField.wide), second \(t), mist \(s.mist[k]), height \(s.height[k])")
        jump = max(jump, abs(s.height[k] - old.height[k]))
      }
      old = s
      let clear = Float(exp(-s.depth(SIMD3(0, 14, 62), SIMD3(0, 1.5, 4))))
      least = min(least, clear)
      most = max(most, clear)
    }
    must(jump < 2, "no bank jumps, worst \(jump) m in half a second")
    func share(_ f: MistField) -> Float {
      var n: Float = 0, all: Float = 0
      for x in stride(from: -42.0, through: 42, by: 7) { for z in stride(from: 6.0, through: 46, by: 5) { all += 1; if exp(-f.sheet.depth(SIMD3(0, 14, 62), SIMD3(x, 1.2, z))) < 0.5 { n += 1 } } }
      return n / all
    }
    var held = [Float]()
    for bank in [Float(0), 0.3, 0.65, 1] {
      var a = air, sum: Float = 0, top: Float = 0
      a.bank = bank
      let f = field(11)
      for k in 1...40 { f.advance(to: Double(k) * 30) { _ in a }; if k > 10 { let v = share(f); sum += v / 30; top = max(top, v) } }
      held.append(sum)
      must(top < 0.85, "a bank hides part of the field, never all, \(top) at \(bank)")
    }
    must(held[0] < 0.02 && held[1] < 0.15 && held[2] > held[1] + 0.08 && held[3] > held[2], "mist follows the bank, \(held)")
    var a = air
    let fade = field(12)
    fade.advance(to: 600) { _ in a }
    a.bank = 0
    fade.advance(to: 1000) { _ in a }
    must(share(fade) < 0.05, "the bank lifts when Weather ends it")
    let far = one.sheet.depth(SIMD3(0, 14, 62), SIMD3(0, 14, 62))
    must(far == 0, "no air, no mist")
    one.reset(seed: 7)
    one.advance(to: 300) { _ in air }
    must(one.mist == two.mist, "a new night starts clean")
    let began = DispatchTime.now().uptimeNanoseconds
    two.advance(to: 360) { _ in air }
    let cost = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6 / 120
    print("share of the field veiled at bank 0, 0.3, 0.65, 1:", held)
    print("mist checks passed: field view clear between", least, "and", most, "largest step", jump, "m,", cost, "ms a step")
  }
}
