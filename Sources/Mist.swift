import Foundation
#if canImport(Metal)
import Metal
import simd
#endif

final class MistField: @unchecked Sendable {
  struct Air: Equatable {
    var wind = SIMD2<Float>(3, 1)
    var gust: Float = 0
    var fog: Float = 0.4
    var bank: Float = 0
    var wetness: Float = 0.25
    var rain: Float = 0
    var temperature: Float = 6
    var base: Float = 160
  }

  struct Fire: Equatable {
    var x: Float
    var z: Float
    var power: Float
  }

  struct Land {
    var ground: (Float, Float) -> Float
    var water: (Float, Float) -> SIMD4<Float>
  }

  static let west: Float = -256
  static let north: Float = -312
  static let cell: Float = 4
  static let wide = 128
  static let deep = 144
  static let count = wide * deep
  static let beat = 0.5
  static let densest: Float = 0.050
  static let scarfHalf: Float = 9
  static let tallest: Float = 9
  static let prelude = 240.0

  private(set) var seed: UInt64
  private(set) var time = -MistField.prelude
  private(set) var altitude: Float = 40
  private(set) var ground: [Float]
  private(set) var height: [Float]
  private(set) var mist: [Float]
  private(set) var scarf: [Float]
  private(set) var pulse = SIMD4<Float>.zero
  private(set) var covered: Float = 0
  private var floor: [Float]
  private var east: [Float]
  private var south: [Float]
  private var stream: [Float]
  private var damp: [Float]
  private var open: [Float]
  private var gapX: [Float]
  private var gapZ: [Float]
  private var alongX: [SIMD2<Float>]
  private var alongZ: [SIMD2<Float>]
  private var rise: [SIMD2<Float>]
  private var share: [Float]
  private var freshH: [Float]
  private var freshM: [Float]
  private var fires = [Fire]()
  private var patch: [Float]
  private var later: [Float]
  private var turn = Int.min
  private var ribs: [Float]
  private var bend = Int.min

  init(seed: UInt64, land: Land) {
    self.seed = seed
    let n = Self.count, wide = Self.wide, deep = Self.deep
    var ground = [Float](repeating: 0, count: n), stream = ground, damp = ground, open = ground
    for j in 0..<deep {
      for i in 0..<wide {
        let x = Self.west + (Float(i) + 0.5) * Self.cell, z = Self.north + (Float(j) + 0.5) * Self.cell
        ground[j * wide + i] = (land.ground(x - 1, z - 1) + land.ground(x + 1, z - 1) + land.ground(x - 1, z + 1) + land.ground(x + 1, z + 1)) / 4
        let w = land.water(x, z)
        stream[j * wide + i] = (exp(-max(0, w.x) / 7) + 0.30 * exp(-max(0, w.x) / 26)) * (0.7 + 0.5 * w.w)
        damp[j * wide + i] = min(1, max(0, w.z))
      }
    }
    for j in 0..<deep {
      for i in 0..<wide {
        var sum: Float = 0, total: Float = 0
        for (dx, dz, w) in [(6, 0, 1), (-6, 0, 1), (0, 6, 1), (0, -6, 1), (12, 0, 1), (-12, 0, 1), (0, 12, 1), (0, -12, 1)] as [(Int, Int, Float)] {
          let a = min(wide - 1, max(0, i + dx)), b = min(deep - 1, max(0, j + dz))
          sum += ground[b * wide + a] * w
          total += w
        }
        let stand = ground[j * wide + i] - sum / total
        open[j * wide + i] = Self.ease(-14, 10, stand)
      }
    }
    for k in 0..<n { damp[k] = min(1, damp[k] * 0.7 + 0.55 * (1 - open[k]) * Self.ease(34, 6, ground[k]) + 0.40 * Self.ease(12, 0, ground[k])) }
    var floor = ground
    for leg in Site.course.legs {
      let dx = Float(leg.to.x - leg.from.x), dz = Float(leg.to.z - leg.from.z)
      let steps = max(1, Int(leg.length))
      for s in 0...steps {
        let t = Float(s) / Float(steps)
        let x = Float(leg.from.x) + dx * t, z = Float(leg.from.z) + dz * t
        if Site.gates.contains(where: { hypot(Float($0.at.x) - x, Float($0.at.z) - z) < Float($0.width) / 2 + 1 }) { continue }
        let i = Int((x - Self.west) / Self.cell), j = Int((z - Self.north) / Self.cell)
        let k = j * wide + i
        floor[k] = max(floor[k], ground[k] + Float(leg.height))
      }
    }
    self.ground = ground
    self.floor = floor
    self.stream = stream
    self.damp = damp
    self.open = open
    height = [Float](repeating: 0.5, count: n)
    mist = [Float](repeating: 0, count: n)
    scarf = mist
    east = mist
    south = mist
    share = mist
    patch = mist
    later = mist
    ribs = mist
    freshH = mist
    freshM = mist
    gapX = mist
    gapZ = mist
    alongX = [SIMD2<Float>](repeating: SIMD2(1, 0), count: n)
    alongZ = [SIMD2<Float>](repeating: SIMD2(0, 1), count: n)
    rise = [SIMD2<Float>](repeating: .zero, count: n)
    for j in 1..<(deep - 1) {
      for i in 1..<(wide - 1) {
        let k = j * wide + i
        rise[k] = SIMD2(ground[k + 1] - ground[k - 1], ground[k + wide] - ground[k - wide]) / (2 * Self.cell)
      }
    }
    let (a, b) = Self.streamlines(ground, level: 40)
    alongX = a
    alongZ = b
  }

  func set(fires: [Fire]) { self.fires = fires }

  func reset(seed: UInt64? = nil) {
    self.seed = seed ?? self.seed
    time = -Self.prelude
    turn = .min
    bend = .min
    for k in 0..<Self.count {
      height[k] = 0.5
      mist[k] = 0
      scarf[k] = 0
      east[k] = 0
      south[k] = 0
    }
    fires = []
  }

  static func ease(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
  }

  static func share(_ bank: Float) -> Float {
    let marks: [(Float, Float)] = [(0, 0), (0.2, 0.01), (0.3, 0.05), (0.5, 0.29), (0.65, 0.37), (0.8, 0.41), (1, 0.45)]
    for (a, b) in zip(marks, marks.dropFirst()) where bank < b.0 { return a.1 + (b.1 - a.1) * max(0, bank - a.0) / (b.0 - a.0) }
    return marks[marks.count - 1].1
  }

  static func hash(_ seed: UInt64, _ channel: Int, _ cell: Int) -> Float {
    var z = seed &+ UInt64(truncatingIfNeeded: channel) &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(bitPattern: Int64(cell)) &* 0xD1B5_4A32_D192_ED03
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return Float((z ^ (z >> 31)) >> 40) / 16_777_216
  }

  static func wave(seed: UInt64, time: Double, period: Double, channel: Int) -> Float {
    let shift = Double(hash(seed, channel, -7)) * 40
    let x = time / period + shift
    let i = Int(x.rounded(.down)), f = Float(x - x.rounded(.down))
    let strong = hash(seed, channel, i)
    guard strong > 0.20 else { return 0 }
    let begin = 0.05 + 0.22 * hash(seed, channel + 31, i), end = begin + 0.42 + 0.26 * hash(seed, channel + 57, i)
    let up = ease(begin, begin + 0.24, f), down = 1 - ease(end - 0.26, end, f)
    return up * down * (0.5 + 0.5 * ease(0.20, 0.70, strong))
  }

  static func order(seed: UInt64, time: Double, period: Double, channel: Int) -> Int {
    Int((time / period + Double(hash(seed, channel, -7)) * 40).rounded(.down))
  }

  private static func lumps(_ x: Float, _ z: Float, _ seed: UInt64) -> Float {
    let i = Int(x.rounded(.down)), j = Int(z.rounded(.down)), f = x - Float(i), g = z - Float(j)
    let u = f * f * (3 - 2 * f), v = g * g * (3 - 2 * g)
    func at(_ a: Int, _ b: Int) -> Float { hash(seed, a &* 7919, b) }
    return (at(i, j) * (1 - u) + at(i + 1, j) * u) * (1 - v) + (at(i, j + 1) * (1 - u) + at(i + 1, j + 1) * u) * v
  }

  private func scatter(_ index: Int, into field: inout [Float], long: Float, short: Float, _ low: Float, _ high: Float) {
    let salt = seed ^ (UInt64(bitPattern: Int64(index)) &* 0xA24B_AED4_963E_E407)
    for j in 0..<Self.deep {
      for i in 0..<Self.wide {
        let x = Float(i) * Self.cell, z = Float(j) * Self.cell
        let v = 0.62 * Self.lumps(x / long, z / long, salt) + 0.38 * Self.lumps(x / short, z / short, salt &+ 5)
        field[j * Self.wide + i] = Self.ease(low, high, v)
      }
    }
  }

  static func waves(seed: UInt64, time: Double) -> SIMD4<Float> {
    SIMD4(
      wave(seed: seed, time: time, period: 330, channel: 1), wave(seed: seed, time: time, period: 470, channel: 2),
      wave(seed: seed, time: time, period: 290, channel: 3), wave(seed: seed, time: time, period: 410, channel: 4))
  }

  private static func streamlines(_ ground: [Float], level: Float) -> ([SIMD2<Float>], [SIMD2<Float>]) {
    let n = count
    var solid = [Float](repeating: 1, count: n)
    for k in 0..<n { solid[k] = 1 - 0.96 * ease(level - 6, level + 14, ground[k]) }
    func solve(_ way: SIMD2<Float>) -> [SIMD2<Float>] {
      var p = [Float](repeating: 0, count: n)
      for j in 0..<deep { for i in 0..<wide { p[j * wide + i] = Float(i) * way.x + Float(j) * way.y } }
      for _ in 0..<220 {
        for j in 1..<(deep - 1) {
          for i in 1..<(wide - 1) {
            let k = j * wide + i
            let a = solid[k] + solid[k - 1], b = solid[k] + solid[k + 1], c = solid[k] + solid[k - wide], d = solid[k] + solid[k + wide]
            let next = (p[k - 1] * a + p[k + 1] * b + p[k - wide] * c + p[k + wide] * d) / (a + b + c + d)
            p[k] += (next - p[k]) * 1.8
          }
        }
      }
      var out = [SIMD2<Float>](repeating: way, count: n)
      for j in 1..<(deep - 1) {
        for i in 1..<(wide - 1) {
          let k = j * wide + i
          var v = SIMD2(p[k + 1] - p[k - 1], p[k + wide] - p[k - wide]) * 0.5 * (0.25 + 0.75 * solid[k])
          let speed = (v * v).sum().squareRoot()
          if speed > 1.7 { v *= 1.7 / speed }
          out[k] = v
        }
      }
      return out
    }
    return (solve(SIMD2(1, 0)), solve(SIMD2(0, 1)))
  }

  func advance(to goal: Double, _ air: (Double) -> Air) {
    if goal < time - 1 { reset() }
    while time + Self.beat <= goal {
      time += Self.beat
      step(air(time))
    }
  }

  private func step(_ air: Air) {
    let wide = Self.wide, deep = Self.deep, dt = Float(Self.beat), edge = Self.cell
    let speed = (air.wind * air.wind).sum().squareRoot()
    let calm = 1 - Self.ease(3.5, 12, speed)
    let bank = min(1, max(0, air.bank)), say = bank.squareRoot(), own = Self.waves(seed: seed, time: time)
    pulse = SIMD4(max(say * (0.7 + 0.3 * own.x), 0.04 * own.x), say * (0.65 + 0.35 * own.y), say * (0.6 + 0.4 * own.z), max(say * (0.75 + 0.25 * own.w), 0.024 * own.w))
    var held: Float = 0, cells: Float = 0
    for j in 79...96 {
      for i in 52...75 {
        let h = height[j * wide + i]
        held += Self.ease(4, 6.5, Self.thick(mist[j * wide + i] / max(0.05, h)) * h)
        cells += 1
      }
    }
    covered = held / cells
    let part = time / 410 + Double(Self.hash(seed, 4, -7)) * 40, index = Int(part.rounded(.down))
    if index != turn {
      if index == turn + 1 { swap(&patch, &later) } else { scatter(index, into: &patch, long: 74, short: 31, 0, 1) }
      scatter(index + 1, into: &later, long: 74, short: 31, 0, 1)
      turn = index
    }
    let change = Self.ease(0.25, 1, Float(part - part.rounded(.down))), wanted = min(0.9, 1.2 * Self.share(bank))
    var seen = [Float]()
    for j in 79...96 { for i in 52...75 { let k = j * wide + i; seen.append(patch[k] + (later[k] - patch[k]) * change + 0.3 * damp[k]) } }
    seen.sort()
    let shore = wanted > 0.004 ? seen[Int(Float(seen.count - 1) * (1 - wanted))] : 9
    let mood: Float = 1.5
    let heavy: Float = 0.10 * (0.55 + 0.45 * calm)
    let push = air.wind * 0.30
    let grip = 0.004 + 0.0032 * speed
    let lose = dt * (1 / 210 + 0.0011 * max(0, speed - 3))
    let dry = dt * (0.0018 * max(0, speed - 3.5) * (1 - say) + 0.003 * air.rain * (1 - say)), clear = dt * (0.012 + 0.06 * say), stay = dt * 0.008, fill = dt * 0.05 * (1 + 0.45 * speed)
    let cooling = dt * 0.0125 * (0.4 + 0.6 * calm)
    let boil = dt * 0.105 * mood * pulse.x
    let spill = mood * pulse.y * 0.5

    floor.withUnsafeBufferPointer { floor in
      height.withUnsafeMutableBufferPointer { height in
        mist.withUnsafeMutableBufferPointer { mist in
          east.withUnsafeMutableBufferPointer { east in
            south.withUnsafeMutableBufferPointer { south in
              for j in 1..<(deep - 1) {
                for i in 1..<(wide - 1) {
                  let k = j * wide + i
                  let here = floor[k] + height[k], h = height[k]
                  let e = k + 1, s = k + wide
                  var u = east[k] - dt * heavy * (floor[e] + height[e] - here) / edge
                  let hu = max(0.4, 0.5 * (h + height[e]))
                  u = (u + dt * grip * push.x * open[k]) / (1 + dt * (0.035 * abs(u) / hu + 0.006 + grip * open[k]))
                  east[k] = min(2.6, max(-2.6, u))
                  var v = south[k] - dt * heavy * (floor[s] + height[s] - here) / edge
                  let hv = max(0.4, 0.5 * (h + height[s]))
                  v = (v + dt * grip * push.y * open[k]) / (1 + dt * (0.035 * abs(v) / hv + 0.006 + grip * open[k]))
                  south[k] = min(2.6, max(-2.6, v))
                }
              }
              share.withUnsafeMutableBufferPointer { share in
                for j in 1..<(deep - 1) {
                  for i in 1..<(wide - 1) {
                    let k = j * wide + i
                    let out = max(0, east[k]) + max(0, -east[k - 1]) + max(0, south[k]) + max(0, -south[k - wide])
                    share[k] = min(1, 0.9 * edge / max(1e-4, out * dt))
                  }
                }
                let ratio = dt / edge
                freshH.withUnsafeMutableBufferPointer { freshH in
                  freshM.withUnsafeMutableBufferPointer { freshM in
                    for j in 1..<(deep - 1) {
                      for i in 1..<(wide - 1) {
                        let k = j * wide + i, w = k - 1, n = k - wide
                        func pass(_ q: Float, _ a: Int, _ b: Int) -> (Float, Float) {
                          let from = q > 0 ? a : b
                          let g = q * share[from]
                          return (g * height[from], g * mist[from])
                        }
                        let a = pass(east[k], k, k + 1), b = pass(east[w], w, k), c = pass(south[k], k, k + wide), d = pass(south[n], n, k)
                        freshH[k] = height[k] - ratio * (a.0 - b.0 + c.0 - d.0)
                        freshM[k] = mist[k] - ratio * (a.1 - b.1 + c.1 - d.1)
                      }
                    }
                    for j in 1..<(deep - 1) {
                      for i in 1..<(wide - 1) {
                        let k = j * wide + i
                        var h = max(0.05, freshH[k])
                        h += cooling * (1.25 - 0.7 * open[k])
                        let own = Self.ease(shore - 0.05, shore + 0.05, patch[k] + (later[k] - patch[k]) * change + 0.3 * damp[k])
                        h -= dt * 0.03 * max(0, h - Self.tallest) + h * lose * (0.6 + 0.9 * open[k]) * (1 - 0.8 * own) + dt * 0.0006 * h * h
                        var m = max(0, freshM[k])
                        let most = 1.15 * h
                        let room = max(0, 1 - h / Self.tallest)
                        m += boil * stream[k] * 6 * max(0, 1 - m / most) + fill * own * max(0, most - m)
                        h += boil * stream[k] * 2.6 * room + fill * own * Self.tallest * room
                        m -= m * (dry * (0.55 + 1.1 * open[k]) + stay * own + clear * (1 - own))
                        height[k] = min(26, h)
                        mist[k] = min(m, 1.15 * height[k])
                      }
                    }
                  }
                }
              }
              let tall = 1.2 + 10 * spill
              for i in 1..<(wide - 1) {
                for j in 0..<3 {
                  let k = j * wide + i
                  let sag = Self.ease(46, 16, floor[k])
                  let h = 0.4 + tall * sag
                  height[k] += (h - height[k]) * 0.06
                  let m = height[k] * min(1.1, 1.9 * spill) * sag
                  mist[k] = min(1.15 * height[k], mist[k] + (m - mist[k]) * 0.06)
                }
                let last = (deep - 1) * wide + i
                height[last] = 0.2
                mist[last] = 0
                height[last - wide] *= 0.97
                mist[last - wide] *= 0.97
              }
              for j in 0..<deep {
                for i in [0, wide - 1] {
                  height[j * wide + i] = 0.2
                  mist[j * wide + i] = 0
                }
              }
              for f in fires {
                let ci = Int((f.x - Self.west) / edge), cj = Int((f.z - Self.north) / edge)
                let reach = min(4, 1 + Int(f.power * 1.5))
                guard ci > reach, cj > reach, ci < wide - reach - 1, cj < deep - reach - 1 else { continue }
                for dj in -reach...reach {
                  for di in -reach...reach {
                    let far = Float(di * di + dj * dj).squareRoot() / Float(reach + 1)
                    guard far < 1 else { continue }
                    let k = (cj + dj) * wide + ci + di
                    let warm = min(0.5, dt * 0.09 * f.power * (1 - far))
                    mist[k] *= 1 - warm
                    height[k] = min(26, height[k] * (1 + warm * 0.4))
                  }
                }
              }
            }
          }
        }
      }
    }
    wrap(air, speed: speed, dt: dt)
  }

  private func wrap(_ air: Air, speed: Float, dt: Float) {
    let wide = Self.wide, deep = Self.deep
    altitude += (min(74, max(26, air.base * 0.29 - 4 + 10 * (Self.hash(seed, 91, Int(time / 600)) - 0.5))) - altitude) * dt / 90
    let blow = air.wind * 0.42
    let index = Self.order(seed: seed, time: time, period: 290, channel: 3)
    if index != bend {
      bend = index
      scatter(index &+ 4000, into: &ribs, long: 96, short: 38, 0.36, 0.70)
    }
    let gain = dt * pulse.z
    let fade = dt * (1 / 120 + 0.0016 * max(0, speed - 5))
    let altitude = altitude, top = Float(wide) - 1.001, end = Float(deep) - 1.001
    ground.withUnsafeBufferPointer { ground in
      alongX.withUnsafeBufferPointer { alongX in
        alongZ.withUnsafeBufferPointer { alongZ in
          rise.withUnsafeBufferPointer { rise in
            ribs.withUnsafeBufferPointer { ribs in
              scarf.withUnsafeBufferPointer { scarf in
                freshM.withUnsafeMutableBufferPointer { fresh in
                  for j in 0..<deep {
                    for i in 0..<wide {
                      let k = j * wide + i
                      let v = (alongX[k] * blow.x + alongZ[k] * blow.y) * (dt / Self.cell)
                      let x = min(top, max(0, Float(i) - v.x)), z = min(end, max(0, Float(j) - v.y))
                      let a = Int(x), b = Int(z), f = x - Float(a), g = z - Float(b), q = b * wide + a
                      var s = (scarf[q] * (1 - f) + scarf[q + 1] * f) * (1 - g) + (scarf[q + wide] * (1 - f) + scarf[q + wide + 1] * f) * g
                      let far = abs(ground[k] - altitude - 3)
                      if s < 1e-4, far > 34 {
                        fresh[k] = 0
                        continue
                      }
                      let lift = rise[k].x * blow.x + rise[k].y * blow.y
                      let near = 1 - Self.ease(8, 34, far)
                      s += gain * near * max(0, 0.05 + lift * 0.16) * ribs[k] * 1.3 * (1.1 - s)
                      s -= s * fade * (1 + 3.2 * max(0, -lift) + 2.2 * (1 - near))
                      fresh[k] = min(1.1, max(0, s))
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
    swap(&scarf, &freshM)
  }

  static func thick(_ c: Float) -> Float {
    let t = min(1, max(0, (c - 0.33) / 0.75))
    return t * t * (3 - 2 * t) * 0.94
  }

  static func stand(_ height: Float, _ c: Float) -> Float { height * 1.15 * (0.2 + 0.8 * ease(0.02, 0.30, c)) + 0.6 }

  struct Sheet {
    var time = 0.0
    var altitude: Float = 40
    var ground = [Float]()
    var height = [Float]()
    var mist = [Float]()
    var scarf = [Float]()

    func strength(_ p: SIMD3<Float>) -> Float {
      guard !ground.isEmpty else { return 0 }
      let x = (p.x - MistField.west) / MistField.cell - 0.5, z = (p.z - MistField.north) / MistField.cell - 0.5
      guard x > 0, z > 0, x < Float(MistField.wide) - 1.001, z < Float(MistField.deep) - 1.001 else { return 0 }
      let i = Int(x), j = Int(z), f = x - Float(i), g = z - Float(j), w = MistField.wide, k = j * w + i
      let a = (1 - f) * (1 - g), b = f * (1 - g), c = (1 - f) * g, d = f * g
      let base = ground[k] * a + ground[k + 1] * b + ground[k + w] * c + ground[k + w + 1] * d, above = max(0, p.y - base)
      let deep = height[k] * a + height[k + 1] * b + height[k + w] * c + height[k + w + 1] * d
      var sum: Float = 0
      if above < deep * 1.15 + 0.6 {
        let load = (mist[k] * a + mist[k + 1] * b + mist[k + w] * c + mist[k + w + 1] * d) / max(0.05, deep)
        sum = MistField.thick(load * (1 - MistField.ease(0.25, 1, above / MistField.stand(deep, load))))
      }
      let band = abs(p.y - altitude) / MistField.scarfHalf
      if band < 1 {
        let s = scarf[k] * a + scarf[k + 1] * b + scarf[k + w] * c + scarf[k + w + 1] * d
        sum = max(sum, MistField.thick(s * (1 - MistField.ease(0.15, 1, band)) * exp(-above / 26)))
      }
      return sum
    }

    func depth(_ from: SIMD3<Double>, _ to: SIMD3<Double>) -> Double {
      let a = SIMD3<Float>(from), b = SIMD3<Float>(to)
      let way = b - a, far = (way * way).sum().squareRoot()
      guard far > 0.5 else { return 0 }
      let tall = abs(way.y), low = tall > 12 ? 12 / tall : 1, down = way.y < 0
      func part(_ from: Float, _ to: Float, _ steps: Int) -> Float {
        var sum: Float = 0
        for i in 0..<steps {
          let t = from + (to - from) * (Float(i) + 0.5) / Float(steps)
          sum += strength(a + way * (down ? 1 - t : t))
        }
        return sum / Float(steps) * (to - from)
      }
      var sum = part(0, low, max(min(24, 4 + Int(far * low / 7)), Int(tall * low / 0.8)))
      if low < 1 { sum += part(low, 1, min(24, 4 + Int(far * (1 - low) / 7))) }
      return Double(sum * far * MistField.densest)
    }
  }

  var sheet: Sheet { Sheet(time: time, altitude: altitude, ground: ground, height: height, mist: mist, scarf: scarf) }
}

#if canImport(Metal)
let mistShader = """
#include <metal_stdlib>
using namespace metal;

struct MistCorner { float4 position [[attribute(0)]]; };
struct MistSpot { float4 position [[position]]; float2 uv; };
struct MistKnobs {
  float4 view, right, up, back, eye, moon, moonTone, skyTone, warmTone, air, tone, drift, fine;
};
static MistKnobs mistLoad(texture2d<float> t) {
  MistKnobs k;
  k.view = t.read(uint2(0, 0));
  k.right = t.read(uint2(1, 0));
  k.up = t.read(uint2(2, 0));
  k.back = t.read(uint2(3, 0));
  k.eye = t.read(uint2(4, 0));
  k.moon = t.read(uint2(5, 0));
  k.moonTone = t.read(uint2(6, 0));
  k.skyTone = t.read(uint2(7, 0));
  k.warmTone = t.read(uint2(8, 0));
  k.air = t.read(uint2(9, 0));
  k.tone = t.read(uint2(10, 0));
  k.drift = t.read(uint2(11, 0));
  k.fine = t.read(uint2(12, 0));
  return k;
}
constexpr sampler mistFlow(coord::normalized, address::clamp_to_edge, filter::linear);
constexpr sampler mistPick(coord::normalized, address::clamp_to_edge, filter::nearest);
constexpr sampler mistRoll(coord::normalized, address::repeat, filter::linear, mip_filter::linear);

static float mistReachOf(float d, float4 view) { return view.x * view.y / (view.x + d * (view.y - view.x)); }
static float mistRoom(float z, MistKnobs k, float high) { return max(1.2, 3.0 * z * k.view.w / high); }
static float2 mistPlace(float2 xz) { return float2((xz.x + 256.0) / 512.0, (xz.y + 312.0) / 576.0); }
static float3 mistWay(float2 uv, MistKnobs k) {
  return k.right.xyz * ((uv.x * 2.0 - 1.0) * k.view.z) + k.up.xyz * ((1.0 - uv.y * 2.0) * k.view.w) - k.back.xyz;
}

vertex MistSpot mistVertex(MistCorner v [[stage_in]]) {
  MistSpot r;
  r.position = float4(v.position.xy, 0.0, 1.0);
  r.uv = float2(v.position.x * 0.5 + 0.5, 0.5 - v.position.y * 0.5);
  return r;
}
vertex MistSpot mistPlain(uint i [[vertex_id]]) {
  float2 p = float2(float((i << 1) & 2), float(i & 2));
  MistSpot r;
  r.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
  r.uv = float2(p.x, 1.0 - p.y);
  return r;
}

static float4 mistCubic(texture2d<float> t, float2 uv) {
  float2 size = float2(t.get_width(), t.get_height());
  float2 p = uv * size - 0.5, f = fract(p), i = floor(p);
  float2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0, w1 = (4.0 - 6.0 * f * f + 3.0 * f * f * f) / 6.0, w3 = f * f * f / 6.0, w2 = 1.0 - w0 - w1 - w3;
  float2 a = w0 + w1, b = w2 + w3, pa = (i - 0.5 + w1 / a) / size, pb = (i + 1.5 + w3 / b) / size;
  return (t.sample(mistFlow, float2(pa.x, pa.y)) * a.x + t.sample(mistFlow, float2(pb.x, pa.y)) * b.x) * a.y
    + (t.sample(mistFlow, float2(pa.x, pb.y)) * a.x + t.sample(mistFlow, float2(pb.x, pb.y)) * b.x) * b.y;
}

fragment float4 mistCook(MistSpot r [[stage_in]], texture2d<float> mistKnobs [[texture(0)]], texture2d<float> mistGrid [[texture(1)]],
                         texture3d<float> mistNoise [[texture(2)]], texture2d<float> mistNext [[texture(3)]]) {
  MistKnobs k = mistLoad(mistKnobs);
  float2 at = r.uv * float2(512.0, 576.0);
  float2 q = at / 150.0 + k.drift.xy * 0.6;
  float2 bend = float2(mistNoise.sample(mistRoll, float3(q, 0.13), level(1.0)).r, mistNoise.sample(mistRoll, float3(q, 0.63), level(1.0)).r) - 0.5;
  float2 far = at / 49.0 + k.drift.xy * 1.8, near = at / 20.0 + k.drift.xy * 4.4, shred = at / 11.0 + k.drift.xy * 8.0;
  float2 wide = float2(mistNoise.sample(mistRoll, float3(far, 0.21), level(0.0)).r, mistNoise.sample(mistRoll, float3(far, 0.74), level(0.0)).r) - 0.5;
  float2 fine = float2(mistNoise.sample(mistRoll, float3(near, 0.09), level(0.0)).r, mistNoise.sample(mistRoll, float3(near, 0.55), level(0.0)).r) - 0.5;
  float2 off = r.uv + (bend * 20.0 + wide * 40.0 + fine * 18.0) / float2(512.0, 576.0);
  float4 v = mix(mistCubic(mistGrid, off), mistCubic(mistNext, off), k.right.w);
  float4 own = mix(mistCubic(mistGrid, r.uv), mistCubic(mistNext, r.uv), k.right.w);
  float3 ring = 0.0;
  for (int i = 0; i < 8; ++i) {
    float turn = float(i) * 0.7854, far = i % 2 == 0 ? 6.0 : 12.0;
    float2 p = off + float2(cos(turn), sin(turn)) * far / float2(512.0, 576.0);
    ring += mix(mistGrid.sample(mistFlow, p).rag, mistNext.sample(mistFlow, p).rag, k.right.w) * 0.125;
  }
  float rag = mistNoise.sample(mistRoll, float3(near, 0.33), level(0.0)).r * 0.5 + mistNoise.sample(mistRoll, float3(shred, 0.92), level(0.0)).r * 0.5;
  float torn = smoothstep(0.47, 0.60, rag), edge = saturate(1.0 - ring.x / max(v.r, 0.05)) + smoothstep(0.75, 0.3, ring.x);
  v.r = max(v.r * (1.0 - 0.5 * saturate(edge) * (1.0 - torn)), ring.x * torn * 1.0);
  float foot = own.g - own.a, tall = max(0.6, max(min(v.a, v.g - foot), min(ring.y * 0.7, ring.z - foot) * torn));
  float2 pace = 5.0 / float2(512.0, 576.0), east = mistGrid.sample(mistFlow, r.uv + float2(pace.x, 0.0)).ga - mistGrid.sample(mistFlow, r.uv - float2(pace.x, 0.0)).ga;
  float2 south = mistGrid.sample(mistFlow, r.uv + float2(0.0, pace.y)).ga - mistGrid.sample(mistFlow, r.uv - float2(0.0, pace.y)).ga;
  float steep = length(float2(east.x - east.y, south.x - south.y)) * 0.1;
  v.r *= 1.0 - smoothstep(0.7, 1.5, steep) * (1.0 - smoothstep(3.0, 8.0, tall));
  own = float4(own.r, foot + tall, own.b, tall);
  float hump = mistNoise.sample(mistRoll, float3(at / 49.0 + k.drift.xy * 1.8, 0.37), level(0.0)).r * 0.62 + mistNoise.sample(mistRoll, float3(at / 20.0 + k.drift.xy * 4.4, 0.81), level(0.0)).r * 0.38;
  float swell = clamp((bend.x + bend.y) * 0.35 + (hump - 0.5) * 2.2, -0.62, 0.7);
  return float4(v.r, own.g + own.a * swell, mix(v.b, own.b, 0.3), own.a * (1.0 + swell));
}

fragment float4 mistLit(MistSpot r [[stage_in]], texture2d<float> mistKnobs [[texture(0)]], texture2d<float> mistGlow [[texture(1)]],
                        texture2d<float> mistLand [[texture(2)]], texture2d<float> mistCloud [[texture(3)]], texture2d<float> mistCamp [[texture(4)]]) {
  MistKnobs k = mistLoad(mistKnobs);
  float2 land = mistLand.sample(mistFlow, r.uv).rg, here = float2(r.uv.x * 512.0 - 256.0, r.uv.y * 576.0 - 312.0);
  float2 xz = here - k.moon.xz * ((land.g + 4.0) / k.moon.y), tent = (here + float2(150.0, 170.0)) / float2(300.0, 267.0);
  float shade = mistCloud.sample(mistFlow, xz / 640.0 + 0.5).r;
  float camp = all(tent == saturate(tent)) ? mistCamp.sample(mistFlow, tent).b * 0.065 : 0.0;
  return float4(land, mistCubic(mistGlow, r.uv).r + camp, shade);
}

fragment float4 mistDim(MistSpot r [[stage_in]], texture2d<float> mistCloud [[texture(0)]]) {
  return float4(mistCloud.sample(mistFlow, r.uv).r, 0.0, 0.0, 1.0);
}

fragment float4 mistRange(MistSpot r [[stage_in]], texture2d<float> mistKnobs [[texture(0)]], texture2d<float> mistDepth [[texture(1)]]) {
  MistKnobs k = mistLoad(mistKnobs);
  constexpr sampler pick(coord::pixel, address::clamp_to_edge, filter::nearest);
  float2 c = floor(r.uv * float2(mistDepth.get_width(), mistDepth.get_height()) + 0.5);
  float4 hi = 0.0, lo = 1.0, sum = 0.0;
  for (int i = 0; i < 9; ++i) {
    float4 d = mistDepth.gather(pick, c + float2(float(i % 3) * 2.0 - 2.0, float(i / 3) * 2.0 - 2.0));
    hi = max(hi, d);
    lo = min(lo, d);
    sum += d;
  }
  float2 span = float2(mistReachOf(max(max(hi.x, hi.y), max(hi.z, hi.w)), k.view), mistReachOf(min(min(lo.x, lo.y), min(lo.z, lo.w)), k.view));
  float room = mistRoom(span.x, k, float(mistDepth.get_height()) / 6.0);
  bool even = span.y < span.x * 1.05 + 0.4 && (span.y - span.x) * abs(mistWay(r.uv, k).y) < room;
  return float4(even ? float2(mistReachOf(dot(sum, float4(1.0 / 36.0)), k.view)) : span, 0.0, 0.0);
}

static float4 mistMarch(MistSpot r, MistKnobs k, float2 span, float pixel, texture2d<float> cook, texture2d<float> lit, texture3d<float> noise, thread float &met) {
  float3 v = mistWay(r.uv, k), eye = k.eye.xyz;
  float pace = length(v), roof = k.back.w, alt = k.up.w;
  float2 z = span;
  float2 xa = (float2(-250.0, -306.0) - eye.xz) / v.xz, xb = (float2(250.0, 258.0) - eye.xz) / v.xz;
  float2 low = min(xa, xb), high = max(xa, xb);
  z.x = max(z.x, max(low.x, low.y));
  z.y = min(z.y, min(high.x, high.y));
  float over = (roof - eye.y) / (abs(v.y) < 1e-4 ? 1e-4 : v.y);
  float stop = v.y < 0.0 ? z.y : min(z.y, over);
  float4 sum = float4(0.0, 0.0, 1.0, span.y);
  met = 0.0;
  if (max(z.x, v.y < 0.0 ? over : z.x) >= stop) { return sum; }
  uint2 c = uint2(r.position.xy) & 3u;
  uint m0 = c.x ^ c.y;
  float jitter = (float(((m0 & 1u) << 3) | ((c.y & 1u) << 2) | ((m0 & 2u)) | ((c.y & 2u) >> 1)) + 0.5) / 16.0;
  float grow = 0.14, base = 1.7 / grow, root = log2(base), rung = log2(1.0 + grow / pace);
  float at = v.y < 0.0 && over > z.x ? max(z.x, exp2(root + floor((log2(over + base) - root) / rung + 0.001) * rung) - base) : z.x;
  float next = exp2(root + (floor((log2(at + base) - root) / rung + 0.001) + 1.0) * rung) - base;
  for (int i = 0; i < 30; ++i) {
    if (at >= stop || sum.z < 0.03) { break; }
    float step = min(next, z.y) - at;
    float3 p = eye + v * (at + step * jitter);
    float2 uv = mistPlace(p.xz);
    float4 f = cook.sample(mistFlow, uv);
    float drop = abs(v.y) * step, mid = eye.y + v.y * (at + step * 0.5);
    float gap = max(mid - drop * 0.5 - f.g, 0.0), band = abs(mid - alt), off = max(band - drop * 0.5 - 9.0, 0.0);
    float open = min(gap, off);
    if (open > 0.0) {
      at = max(next, exp2(root + floor((log2(min(at + open * 0.9 / (abs(v.y) + 4.0 * pace), z.y * 0.999) + base) - root) / rung + 0.001) * rung) - base);
      next = at + (1.7 + grow * at) / pace;
      continue;
    }
    float4 l = lit.sample(mistFlow, uv);
    float under = min(mid + drop * 0.5, f.g), sole = mid - drop * 0.5, part = saturate((f.g - sole) / max(drop, 0.01)), core = 0.5 * (sole + max(sole, under));
    float pool = f.r * saturate((f.g - core) / (0.75 * f.a));
    float scarf = f.b * (1.0 - smoothstep(0.15, 1.0, band / 9.0)) * exp(-max(0.0, p.y - l.g) / 26.0);
    float body = max(pool, scarf);
    if (body > 0.02) {
      float wide = max(at * pixel, step * pace * 0.22);
      float n = noise.sample(mistRoll, p * float3(1.0 / 88.0, 1.0 / 36.0, 1.0 / 88.0) + float3(k.drift.x, k.drift.z, k.drift.y), level(max(0.0, log2(wide / 0.69)))).r;
      float m = noise.sample(mistRoll, p * float3(1.0 / 27.0, 1.0 / 13.0, 1.0 / 27.0) + float3(k.fine.x, k.fine.z, k.fine.y), level(max(0.0, log2(wide / 0.21)))).r;
      float torn = n * 0.60 + m * 0.40, near = 1.0 - smoothstep(30.0, 85.0, at * pace);
      if (near > 0.0) {
        float w = noise.sample(mistRoll, p * float3(1.0 / 8.3, 1.0 / 5.1, 1.0 / 8.3) + float3(k.fine.y, k.fine.z, k.fine.x), level(max(0.0, log2(wide / 0.065)))).r;
        torn += (w - 0.5) * 0.30 * near;
      }
      float low = smoothstep(-0.06, 0.06, pool - scarf), lump = saturate(0.48 + (torn - 0.5) * mix(0.8, 1.9, low));
      float thick = smoothstep(0.0, 0.58, body - (1.0 - lump) * k.drift.w) * mix(0.4, 1.0, smoothstep(5.0, 45.0, (at + step * jitter) * pace));
      float seg = step * pace;
      seg *= mix(1.0, part, low);
      float keep = exp(-thick * k.eye.w * seg), hold = mix(p.y, core, low);
      float deep = max(0.0, mix(alt + 9.0, f.g, low) - hold);
      float self = 0.18 + 0.82 * exp(-deep * body * k.eye.w * 1.1);
      float moonlit = smoothstep(-4.0, 4.5, hold - l.r) * (1.0 - 0.8 * l.a) * self * (0.42 + 1.16 * smoothstep(0.25, 0.75, torn));
      float gain = sum.z * (1.0 - keep);
      sum.x += gain * moonlit;
      sum.y += gain * l.b * exp(-max(p.y - l.g - 6.0, 0.0) * 0.3);
      sum.z *= keep;
      met += thick * seg;
    }
    at = next;
    next += (1.7 + grow * next) / pace;
  }
  return sum;
}

static float4 mistBreath(MistSpot r, MistKnobs k, float2 span, float pixel, texture2d<float> lit, texture3d<float> noise) {
  float3 v = mistWay(r.uv, k), eye = k.eye.xyz;
  float pace = length(v), a = max(4.0, span.x * pace), b = min(44.0, span.y * pace);
  float4 sum = float4(0.0, 0.0, 1.0, 0.0);
  if (k.skyTone.w < 0.01 || b <= a) { return sum; }
  float3 dir = v / pace;
  float4 l = lit.sample(mistFlow, mistPlace(eye.xz + dir.xz * b));
  float over = (l.g + 1.9 - eye.y) / (abs(dir.y) < 1e-3 ? -1e-3 : dir.y);
  if (dir.y < 0.0) { a = max(a, over); } else { b = min(b, over); }
  if (b <= a) { return sum; }
  uint2 c = uint2(r.position.xy) & 3u;
  uint m0 = c.x ^ c.y;
  float jitter = (float(((m0 & 1u) << 3) | ((c.y & 1u) << 2) | ((m0 & 2u)) | ((c.y & 2u) >> 1)) + 0.5) / 16.0, seg = (b - a) * 0.25;
  for (int i = 0; i < 4; ++i) {
    float at = a + seg * (float(i) + jitter);
    float3 p = eye + dir * at;
    float h = max(p.y - l.g, 0.0);
    float n = noise.sample(mistRoll, p * float3(1.0 / 13.0, 1.0 / 6.0, 1.0 / 13.0) + float3(k.fine.x, k.fine.z, k.fine.y), level(max(0.0, log2(max(at * pixel / pace, seg * 0.12) / 0.10)))).r;
    float body = smoothstep(0.36, 0.68, n) * exp(-h * h * 1.6) * smoothstep(4.0, 9.0, at) * (1.0 - smoothstep(26.0, 44.0, at));
    float keep = exp(-body * k.skyTone.w * seg), gain = sum.z * (1.0 - keep);
    sum.x += gain * smoothstep(-1.0, 1.6, p.y - l.r) * (1.0 - 0.8 * l.a) * 0.8;
    sum.y += gain * l.b;
    sum.z *= keep;
  }
  return sum;
}
static float4 mistLay(float4 front, float4 back) { return float4(front.xy + front.z * back.xy, front.z * back.z, back.w); }

fragment float4 mistNear(MistSpot r [[stage_in]], texture2d<float> mistKnobs [[texture(0)]], texture2d<float> mistCooked [[texture(1)]],
                         texture2d<float> mistLitMap [[texture(2)]], texture3d<float> mistNoise [[texture(3)]], texture2d<float> mistSpan [[texture(4)]]) {
  MistKnobs k = mistLoad(mistKnobs);
  float2 span = mistSpan.read(uint2(r.position.xy)).rg;
  float met;
  float4 sum = mistMarch(r, k, float2(k.view.x, span.x), 2.0 * k.view.w / float(mistSpan.get_height()), mistCooked, mistLitMap, mistNoise, met);
  float3 v = mistWay(r.uv, k);
  float pace = length(v), end = span.x * pace;
  float3 dir = v / pace;
  int count = int(k.fine.w);
  for (int i = 0; i < count; ++i) {
    float4 a = mistKnobs.read(uint2(uint(13 + i * 2), 0)), b = mistKnobs.read(uint2(uint(14 + i * 2), 0));
    float3 to = a.xyz - k.eye.xyz;
    float along = dot(to, dir), miss = sqrt(max(dot(to, to) - along * along, 0.0) + 0.12);
    if (miss > b.w) { continue; }
    float glow = (atan((end - along) / miss) + atan(along / miss)) / miss;
    float fall = 1.0 - miss / b.w;
    sum.y += glow * a.w * b.x * fall * fall * mix(1.0, sum.z, saturate(along / end));
  }
  return mistLay(mistBreath(r, k, float2(k.view.x, span.x), 2.0 * k.view.w / float(mistSpan.get_height()), mistLitMap, mistNoise), sum);
}

fragment float4 mistFar(MistSpot r [[stage_in]], texture2d<float> mistKnobs [[texture(0)]], texture2d<float> mistCooked [[texture(1)]],
                        texture2d<float> mistLitMap [[texture(2)]], texture3d<float> mistNoise [[texture(3)]], texture2d<float> mistSpan [[texture(4)]]) {
  float2 span = mistSpan.read(uint2(r.position.xy)).rg;
  MistKnobs k = mistLoad(mistKnobs);
  if (span.y <= span.x) { return float4(0.0, 0.0, 1.0, -1.0); }
  float met, pixel = 2.0 * k.view.w / float(mistSpan.get_height());
  float4 sum = mistMarch(r, k, span, pixel, mistCooked, mistLitMap, mistNoise, met);
  return mistLay(mistBreath(r, k, span, pixel, mistLitMap, mistNoise), sum);
}

fragment float4 mistSoft(MistSpot r [[stage_in]], texture2d<float> mistKnobs [[texture(0)]], texture2d<float> mistSource [[texture(1)]]) {
  int2 c = int2(r.position.xy), last = int2(mistSource.get_width(), mistSource.get_height()) - 1;
  float4 own = mistSource.read(uint2(c));
  if (own.a < 0.0) { return float4(0.0, 0.0, 0.0, 1.0); }
  MistKnobs k = mistLoad(mistKnobs);
  float3 sum = 0.0;
  float total = 0.0, room = 1.5 * mistRoom(own.a, k, float(last.y + 1)), rise = mistWay(r.uv, k).y;
  float2 lean = float2(k.right.y * k.view.z, -k.up.y * k.view.w) * 2.0 / float2(last + 1);
  for (int y = -2; y <= 2; ++y) {
    for (int x = -2; x <= 2; ++x) {
      int2 o = c + int2(x, y);
      o += 4 * (int2(o < 0) - int2(o > last));
      float4 v = mistSource.read(uint2(o));
      float lift = abs((rise + dot(lean, float2(o - c))) * v.a - rise * own.a);
      float w = v.a < 0.0 ? 0.0 : (abs(x) > 1 ? 0.5 : 1.0) * (abs(y) > 1 ? 0.5 : 1.0) / (1.0 + 120.0 * max(0.0, abs(v.a - own.a) / own.a - 0.05) + 6.0 * max(0.0, lift / room - 1.0));
      sum += v.rgb * w;
      total += w;
    }
  }
  sum /= total;
  float open = saturate(dot(normalize(mistWay(r.uv, k)), k.moon.xyz) * 0.5 + 0.5);
  return float4(k.moonTone.rgb * (sum.x * (0.62 + k.moonTone.w * pow(open, 7.0))) + k.skyTone.rgb * ((1.0 - sum.z) * 0.7) + k.warmTone.rgb * sum.y, sum.z);
}

fragment float4 mistAir(MistSpot r [[stage_in]], texture2d<float> mistKnobs [[texture(0)]]) {
  MistKnobs k = mistLoad(mistKnobs);
  float3 way = mistWay(r.uv, k);
  float2 rate = abs(way.xz) / float2(240.0, 268.0), from = float2(k.eye.x, k.eye.z + 22.5) * sign(way.xz) / float2(240.0, 268.0);
  float2 out = max(1.0 - from, 0.0) / max(rate, 1e-5);
  return float4(k.air.x * length(way), way.y / k.air.y, k.tone.w > 0.5 ? min(min(out.x, out.y), 60000.0) : 60000.0, 0.0);
}

fragment float4 mistTone(MistSpot r [[stage_in]], texture2d<float> mistKnobs [[texture(0)]]) {
  MistKnobs k = mistLoad(mistKnobs);
  float ahead = saturate(dot(normalize(mistWay(r.uv, k)), k.moon.xyz));
  return float4(k.tone.rgb * (1.0 + k.warmTone.w * pow(ahead, 6.0)), 1.0);
}

static float4 mistJoin(float4 n, float4 f, float2 s, float z) {
  float share = saturate((z - s.x) / max(s.y - s.x, 0.01));
  return float4(n.rgb + n.a * f.rgb * share, n.a * mix(1.0, f.a, share));
}

static float mistHaze(float4 a, float z) {
  float gone = min(z, a.b), fall = a.g * gone, share = abs(fall) < 1e-3 ? 1.0 - 0.5 * fall : (1.0 - exp(-fall)) / fall;
  return exp(-a.r * gone * share);
}

static float4 mistFull(float4 m, float4 airs, float3 tone, float z, float sky) {
  float through = 0.09 + 0.91 * m.a;
  if (z > sky) { return float4(m.rgb, through); }
  float haze = mistHaze(airs, z);
  return float4(m.rgb + tone * ((1.0 - haze) * through), through * haze);
}

fragment float4 mistWhole(MistSpot r [[stage_in]], texture2d<float> mistKnobs [[texture(0)]], texture2d<float> mistNearMap [[texture(1)]],
                          texture2d<float> mistSpan [[texture(2)]], texture2d<float> mistAirMap [[texture(3)]], texture2d<float> mistToneMap [[texture(4)]]) {
  uint2 q = uint2(r.position.xy);
  return mistFull(mistNearMap.read(q), mistAirMap.read(q), mistToneMap.read(q).rgb, mistSpan.read(q).r, mistKnobs.read(uint2(0, 0)).y * 0.998);
}

fragment float4 mistKey(MistSpot r [[stage_in]], texture2d<float> mistKnobs [[texture(0)]], texture2d<float> mistSpan [[texture(1)]], texture2d<float> mistShadow [[texture(2)]],
                        texture2d<float> mistNearMap [[texture(3)]], texture2d<float> mistFarMap [[texture(4)]], texture2d<float> mistAirMap [[texture(5)]],
                        texture2d<float> mistToneMap [[texture(6)]], texture2d<float> mistWholeMap [[texture(7)]]) {
  MistKnobs k = mistLoad(mistKnobs);
  uint2 q = uint2(r.position.xy);
  float2 s = mistSpan.read(q).rg;
  float z = s.x, sky = k.view.y * 0.998;
  float3 p = k.eye.xyz + mistWay(r.uv, k) * z;
  float2 ground = (p.xz - k.moon.xz * (p.y / k.moon.y)) / 640.0 + 0.5;
  float4 own = mistWholeMap.read(q), deep = mistFull(mistJoin(mistNearMap.read(q), mistFarMap.read(q), s, s.y), mistAirMap.read(q), mistToneMap.read(q).rgb, s.y, sky);
  float4 low = own, high = own;
  float3 way = mistWay(r.uv, k);
  float2 run = float2(z), lift = float2(way.y * z), lean = float2(k.right.y * k.view.z, -k.up.y * k.view.w) * 2.0 / float2(mistSpan.get_width(), mistSpan.get_height());
  float room = mistRoom(z, k, float(mistSpan.get_height()));
  int2 last = int2(mistSpan.get_width(), mistSpan.get_height()) - 1;
  for (int y = -1; y <= 1; ++y) {
    for (int x = -1; x <= 1; ++x) {
      uint2 o = uint2(clamp(int2(q) + int2(x, y), int2(0), last));
      float4 v = mistWholeMap.read(o);
      float n = mistSpan.read(o).r;
      low = min(low, v);
      high = max(high, v);
      run = float2(min(run.x, n), max(run.y, n));
      float rise = (way.y + dot(lean, float2(x, y))) * n;
      lift = float2(min(lift.x, rise), max(lift.y, rise));
    }
  }
  float4 same = float4(float3(0.015 * (0.004 + high.g)), 0.015);
  bool even = all(high - low < same) || (run.y < run.x * 1.12 && run.y < sky && lift.y - lift.x < 2.0 * room);
  float safe = even && all(abs(deep - own) < same) ? 1.0 : 0.0;
  return float4(z > sky ? k.view.y * 4.0 : z, k.air.w * saturate((420.0 - z) * 0.005) * mistShadow.sample(mistFlow, ground).r, safe, max(1.0 / (0.045 * z), abs(way.y) / room));
}

static half mistLit(half3 c) { return saturate(1.0h - 3.0h * (c.r - c.b) / max(c.r, 0.002h)); }

static float mistDeep(depth2d<float> t, float2 uv) { return t.sample(mistPick, uv); }
static float mistDeep(texture2d<float> t, float2 uv) { return t.sample(mistPick, uv).r; }

template <typename Depth>
static float3 mistOver(float3 under, float2 uv, Depth depth, float4 view, thread float &clear, texture2d<half> whole, texture2d<half> key, texture2d<half> near, texture2d<half> far,
                       texture2d<half> span, texture2d<float> airs, texture2d<half> tones) {
  half4 mark = key.sample(mistFlow, uv), m;
  half dim = mark.g;
  bool fits = mark.b > 0.998h;
  float d = 0.0, z = 0.0;
  if (!fits) {
    d = mistDeep(depth, uv);
    z = mistReachOf(d, view);
    fits = abs(float(mark.r) - (d > 0.0 ? z : z * 4.0)) * float(mark.a) < 1.0;
  }
  if (fits) {
    m = whole.sample(mistFlow, uv);
  } else {
    float2 size = float2(near.get_width(), near.get_height()), p = uv * size - 0.5;
    half2 f = half2(fract(p));
    int2 c = int2(floor(p)), last = int2(size) - 1;
    half total = 0.0h;
    m = 0.0h;
    dim = 0.0h;
    for (int i = 0; i < 4; ++i) {
      int2 o = int2(i & 1, i >> 1);
      uint2 q = uint2(clamp(c + o, int2(0), last));
      half2 g = mix(1.0h - f, f, half2(o)), own = key.read(q).ga;
      float2 s = float2(span.read(q).rg);
      half miss = half(min(60.0, max(0.0, max(z - s.y, s.x - z) * float(own.y) - 1.0)));
      half w = (g.x * g.y + 0.002h) / (1.0h + 18.0h * miss), share = half(saturate((z - s.x) / max(s.y - s.x, 0.01)));
      half4 n = near.read(q), b = far.read(q);
      m += half4(n.rgb + b.rgb * (n.a * share), n.a * mix(1.0h, b.a, share)) * w;
      dim += own.x * w;
      total += w;
    }
    m /= total;
    dim /= total;
    m.a = 0.09h + 0.91h * m.a;
    if (d > 0.0) {
      half haze = half(mistHaze(airs.sample(mistFlow, uv), z));
      m.rgb += tones.sample(mistFlow, uv).rgb * ((1.0h - haze) * m.a);
      m.a *= haze;
    }
  }
  clear = float(m.a);
  return float3(m.rgb) + under * float(m.a * (1.0h - dim * mistLit(half3(min(under, 60000.0)))));
}

static float3 mistThin(float3 under, float2 uv, texture2d<half> whole, texture2d<half> key) {
  half4 m = whole.sample(mistFlow, uv);
  return float3(m.rgb) + under * float(m.a * (1.0h - key.sample(mistFlow, uv).g * mistLit(half3(min(under, 60000.0)))));
}

#define LENS_VEIL_MAPS , texture2d<half> mistWholeMap [[texture(10)]], texture2d<half> mistKeyMap [[texture(11)]], texture2d<half> mistNearMap [[texture(12)]], texture2d<half> mistFarMap [[texture(13)]], texture2d<half> mistSpan [[texture(14)]], texture2d<float> mistAirMap [[texture(15)]], texture2d<half> mistToneMap [[texture(16)]]
#define LENS_HAZE_MAPS , texture2d<half> mistWholeMap [[texture(10)]], texture2d<half> mistKeyMap [[texture(11)]]
#define LENS_VEIL(c, uv, depth, view, clear) mistOver(c, uv, depth, view, clear, mistWholeMap, mistKeyMap, mistNearMap, mistFarMap, mistSpan, mistAirMap, mistToneMap)
#define LENS_HAZE(c, uv) mistThin(c, uv, mistWholeMap, mistKeyMap)

fragment float4 mistLast(MistSpot r [[stage_in]], texture2d<float> mistKnobs [[texture(0)]], texture2d<float> mistScene [[texture(1)]], texture2d<float> mistDepth [[texture(2)]] LENS_VEIL_MAPS) {
  uint2 q = uint2(r.position.xy);
  float clear;
  float3 c = LENS_VEIL(mistScene.read(q).rgb, r.uv, mistDepth, mistKnobs.read(uint2(0, 0)), clear);
  float grain = fract(52.9829189 * fract(dot(r.position.xy, float2(0.06711056, 0.00583715)))) - 0.5;
  return float4(max(0.0, c + grain * mistKnobs.read(uint2(5, 0)).w * sqrt(max(c, 0.0))), 1.0);
}

static float mistHash(int3 p, int period, uint salt) {
  uint3 q = uint3((p % period + period) % period);
  uint n = q.x * 1597334677u ^ q.y * 3812015801u ^ q.z * 2798796415u ^ salt * 1183186591u;
  n = (n ^ (n >> 15)) * 2246822519u;
  n = (n ^ (n >> 13)) * 3266489917u;
  return float((n ^ (n >> 16)) & 0xffffffu) / 16777215.0;
}
static float3 mistLean(int3 p, int period, uint salt) {
  return float3(mistHash(p, period, salt), mistHash(p, period, salt + 7u), mistHash(p, period, salt + 13u)) * 2.0 - 1.0;
}
static float mistPerlin(float3 p, int period, uint salt) {
  int3 i = int3(floor(p));
  float3 f = fract(p), u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  float v[8];
  for (int n = 0; n < 8; ++n) {
    int3 o = int3(n & 1, (n >> 1) & 1, n >> 2);
    v[n] = dot(mistLean(i + o, period, salt), f - float3(o));
  }
  return mix(mix(mix(v[0], v[1], u.x), mix(v[2], v[3], u.x), u.y), mix(mix(v[4], v[5], u.x), mix(v[6], v[7], u.x), u.y), u.z);
}
static float mistCell(float3 p, int period, uint salt) {
  int3 i = int3(floor(p));
  float best = 9.0;
  for (int z = -1; z < 2; ++z) { for (int y = -1; y < 2; ++y) { for (int x = -1; x < 2; ++x) {
    int3 o = i + int3(x, y, z);
    float3 at = float3(o) + float3(mistHash(o, period, salt), mistHash(o, period, salt + 3u), mistHash(o, period, salt + 5u)) - p;
    best = min(best, dot(at, at));
  } } }
  return sqrt(best);
}
kernel void mistBake(texture3d<float, access::write> out [[texture(0)]], uint3 id [[thread_position_in_grid]]) {
  float3 p = (float3(id) + 0.5) / float3(out.get_width());
  float3 bend = float3(mistPerlin(p * 4.0, 4, 90u), mistPerlin(p * 4.0, 4, 91u), mistPerlin(p * 4.0, 4, 92u)) * 0.10;
  float3 q = p + bend;
  float soft = mistPerlin(q * 4.0, 4, 1u) + mistPerlin(q * 8.0, 8, 2u) * 0.52 + mistPerlin(q * 16.0, 16, 3u) * 0.27 + mistPerlin(q * 32.0, 32, 4u) * 0.13;
  float puff = 1.0 - (mistCell(q * 6.0, 6, 5u) * 0.62 + mistCell(q * 13.0, 13, 6u) * 0.26 + mistCell(q * 27.0, 27, 8u) * 0.12);
  float v = soft * 1.05 + (puff - 0.42) * 0.85;
  out.write(float4(smoothstep(-0.52, 0.52, v)), id);
}
kernel void mistCast(texture2d<float> peaks [[texture(0)]], texture2d<float> ground [[texture(1)]], texture2d<float, access::write> out [[texture(2)]],
                     constant float4 &moon [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
  float2 xz = float2(id) + 0.5 - float2(256.0, 312.0);
  float flat = length(moon.xz), rise = moon.y / flat;
  float2 way = moon.xz / flat;
  float top = -40.0;
  for (int i = 0; i < 220; ++i) {
    float s = 0.6 + float(i) * 0.7 * (1.0 + float(i) * 0.006);
    float h = peaks.sample(mistFlow, (xz + way * s) / 640.0 + 0.5, level(1.0)).r;
    top = max(top, h - s * rise);
  }
  out.write(float4(top, ground.sample(mistFlow, (float2(id) + 0.5) / float2(512.0, 576.0)).r, 0.0, 1.0), id);
}

kernel void mistEase(texture2d<float> raw [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], uint2 id [[thread_position_in_grid]]) {
  int2 last = int2(raw.get_width(), raw.get_height()) - 1;
  float2 own = raw.read(id).rg;
  float sum = 0.0, total = 0.0;
  for (int y = -5; y <= 5; ++y) {
    for (int x = -5; x <= 5; ++x) {
      float2 v = raw.read(uint2(clamp(int2(id) + int2(x, y) * 3, int2(0), last))).rg;
      float w = exp(-float(x * x + y * y) * 0.10);
      sum += clamp(v.r - v.g, -4.0, 14.0) * w;
      total += w;
    }
  }
  out.write(float4(max(own.r, own.g + sum / total), own.g, 0.0, 1.0), id);
}
"""

final class Mist: @unchecked Sendable {
  struct Lamp {
    var at: SIMD3<Float>
    var power: Float
    var reach: Float = 14
    var glow: Float { power / (1 + power / 34) }
  }

  struct Light {
    var moon = simd_normalize(SIMD3<Float>(-0.80, 0.50, 0.33))
    var moonTone = SIMD3<Float>(0.9, 0.95, 1)
    var skyTone = SIMD3<Float>(0.024, 0.028, 0.036)
    var warmTone = SIMD3<Float>(1, 0.5, 0.18)
    var hazeTone = SIMD3<Float>(0.022, 0.026, 0.032)
    var extinction: Float = 3.912 / 4000
    var scaleHeight: Float = 120
    var shade: Float = 0.4
    var squeezed = true
    var dew: Float = 0.02
  }

  struct Pass {
    var name: String
    var shader: String
    var target: String
    var inputs: [String: String]
  }

  static let passes: [Pass] = [
    Pass(name: "mistRangePass", shader: "mistRange", target: "mistSpan", inputs: ["mistKnobs": "mistKnobs", "mistDepth": "depthT"]),
    Pass(name: "mistNearPass", shader: "mistNear", target: "mistNearRaw", inputs: ["mistKnobs": "mistKnobs", "mistCooked": "mistCooked", "mistLitMap": "mistLitMap", "mistNoise": "mistNoise", "mistSpan": "mistSpan"]),
    Pass(name: "mistFarPass", shader: "mistFar", target: "mistFarRaw", inputs: ["mistKnobs": "mistKnobs", "mistCooked": "mistCooked", "mistLitMap": "mistLitMap", "mistNoise": "mistNoise", "mistSpan": "mistSpan"]),
    Pass(name: "mistNearSoft", shader: "mistSoft", target: "mistNearMap", inputs: ["mistKnobs": "mistKnobs", "mistSource": "mistNearRaw"]),
    Pass(name: "mistFarSoft", shader: "mistSoft", target: "mistFarMap", inputs: ["mistKnobs": "mistKnobs", "mistSource": "mistFarRaw"]),
    Pass(name: "mistAirPass", shader: "mistAir", target: "mistAirMap", inputs: ["mistKnobs": "mistKnobs"]),
    Pass(name: "mistTonePass", shader: "mistTone", target: "mistToneMap", inputs: ["mistKnobs": "mistKnobs"]),
    Pass(
      name: "mistWholePass", shader: "mistWhole", target: "mistWholeMap",
      inputs: ["mistKnobs": "mistKnobs", "mistNearMap": "mistNearMap", "mistSpan": "mistSpan", "mistAirMap": "mistAirMap", "mistToneMap": "mistToneMap"]),
    Pass(name: "mistKeyPass", shader: "mistKey", target: "mistKeyMap", inputs: [
        "mistKnobs": "mistKnobs", "mistSpan": "mistSpan", "mistShadow": "mistShadow", "mistNearMap": "mistNearMap", "mistFarMap": "mistFarMap", "mistAirMap": "mistAirMap",
        "mistToneMap": "mistToneMap", "mistWholeMap": "mistWholeMap",
      ]),
    Pass(
      name: "mistLastPass", shader: "mistLast", target: "COLOR",
      inputs: [
        "mistKnobs": "mistKnobs", "mistScene": "sceneT", "mistDepth": "depthT", "mistWholeMap": "mistWholeMap", "mistKeyMap": "mistKeyMap", "mistNearMap": "mistNearMap", "mistFarMap": "mistFarMap",
        "mistSpan": "mistSpan", "mistAirMap": "mistAirMap", "mistToneMap": "mistToneMap",
      ]),
  ]
  static let targets: [String: (format: String, wide: Int, high: Int, scale: Double)] = [
    "mistSpan": ("rg16f", 0, 0, 1.0 / 6),
    "mistNearRaw": ("rgba16f", 0, 0, 1.0 / 6), "mistFarRaw": ("rgba16f", 0, 0, 1.0 / 6), "mistNearMap": ("rgba16f", 0, 0, 1.0 / 6), "mistFarMap": ("rgba16f", 0, 0, 1.0 / 6),
    "mistAirMap": ("rgba16f", 0, 0, 1.0 / 6), "mistToneMap": ("rgba16f", 0, 0, 1.0 / 6),
    "mistWholeMap": ("rgba16f", 0, 0, 1.0 / 6), "mistKeyMap": ("rgba16f", 0, 0, 1.0 / 6),
  ]
  static let maps = ["mistKnobs", "mistShadow", "mistNoise", "mistCooked", "mistLitMap"]
  static let most = 12
  static let tear: Float = 0.92
  static let shine: Float = 0.42
  static let slots = 13 + most * 2
  nonisolated(unsafe) private(set) static weak var shared: Mist?

  let device: MTLDevice
  let queue: MTLCommandQueue
  let library: MTLLibrary
  let noise, clear: MTLTexture
  let field: MistField
  var light = Light()
  private let knobs, cooked, lit, dim: MTLTexture
  private var grids: [MTLTexture]
  private var glows: [MTLTexture]
  private var land: MTLTexture
  private let stoves: [MTLRenderPipelineState]
  private var older = 0
  private var newer = 0
  private var spell = 0
  private var served = false
  private var kindled = false
  private var stamps = SIMD2(-1e9, -1e9)
  private var roofs = SIMD2<Float>(-20, -20)
  private var sheet = MistField.Sheet()
  private let guardian = NSLock()
  private var values = [SIMD4<Float>](repeating: .zero, count: Mist.slots)
  private var pixels = [SIMD4<Float16>](repeating: .zero, count: MistField.count)
  private var warm = [Float](repeating: 0, count: MistField.count)
  private var embers = [SIMD4<Float16>](repeating: .zero, count: MistField.count)
  private var drift = SIMD3<Double>.zero
  private var fine = SIMD3<Double>.zero

  init?(device: MTLDevice, field: MistField) {
    self.device = device
    self.field = field
    guard let queue = device.makeCommandQueue() else { return nil }
    self.queue = queue
    do { library = try device.makeLibrary(source: Self.source, options: nil) } catch {
      print("mist shader", error)
      return nil
    }
    func make(_ format: MTLPixelFormat, _ w: Int, _ h: Int, _ usage: MTLTextureUsage = .shaderRead, _ mode: MTLStorageMode = .shared) -> MTLTexture? {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
      d.usage = usage
      d.storageMode = mode
      return device.makeTexture(descriptor: d)
    }
    let cube = MTLTextureDescriptor()
    cube.textureType = .type3D
    cube.pixelFormat = .r8Unorm
    (cube.width, cube.height, cube.depth) = (128, 128, 128)
    cube.mipmapLevelCount = 8
    cube.usage = [.shaderRead, .shaderWrite]
    cube.storageMode = .private
    let grids = (0..<3).compactMap { _ in make(.rgba16Float, MistField.wide, MistField.deep) }
    let glows = (0..<3).compactMap { _ in make(.rgba16Float, MistField.wide, MistField.deep) }
    let library = library
    let stoves = ["mistCook", "mistLit", "mistDim"].compactMap { name -> MTLRenderPipelineState? in
      let d = MTLRenderPipelineDescriptor()
      d.vertexFunction = library.makeFunction(name: "mistPlain")
      d.fragmentFunction = library.makeFunction(name: name)
      d.colorAttachments[0].pixelFormat = .rgba16Float
      return try? device.makeRenderPipelineState(descriptor: d)
    }
    guard grids.count + glows.count == 6, stoves.count == 3, let knobs = make(.rgba32Float, Self.slots, 1, .shaderRead, .private),
      let cooked = make(.rgba16Float, 256, 288, [.shaderRead, .renderTarget], .private), let lit = make(.rgba16Float, 256, 288, [.shaderRead, .renderTarget], .private),
      let dim = make(.rgba16Float, 256, 256, [.shaderRead, .renderTarget], .private),
      let noise = device.makeTexture(descriptor: cube), let clear = make(.r8Unorm, 1, 1), let land = make(.rgba16Float, 512, 576, [.shaderRead, .shaderWrite]),
      let bake = library.makeFunction(name: "mistBake"), let state = try? device.makeComputePipelineState(function: bake),
      let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder()
    else { return nil }
    (self.knobs, self.grids, self.glows, self.noise, self.clear, self.land) = (knobs, grids, glows, noise, clear, land)
    (self.cooked, self.lit, self.dim, self.stoves) = (cooked, lit, dim, stoves)
    var zero: UInt8 = 0
    clear.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &zero, bytesPerRow: 1)
    encoder.setComputePipelineState(state)
    encoder.setTexture(noise, index: 0)
    encoder.dispatchThreads(MTLSize(width: 128, height: 128, depth: 128), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 4))
    encoder.endEncoding()
    if let blit = commands.makeBlitCommandEncoder() {
      blit.generateMipmaps(for: noise)
      blit.endEncoding()
    }
    commands.commit()
    commands.waitUntilCompleted()
    cast(peaks: nil)
    Mist.shared = self
  }

  var stamp: Double { guardian.withLock { stamps.y } }

  func texture(_ name: String) -> MTLTexture? {
    switch name {
    case "mistKnobs": return knobs
    case "mistShadow": return dim
    case "mistNoise": return noise
    case "mistCooked": return cooked
    case "mistLitMap": return lit
    case "mistLand": return guardian.withLock { land }
    default: return nil
    }
  }

  func serve(on line: MTLCommandQueue? = nil, stir: Bool, clouds: MTLTexture? = nil, camp: MTLTexture? = nil, wait: Bool = false) {
    guard let commands = (line ?? queue).makeCommandBuffer(), let note = device.makeBuffer(bytes: values, length: Self.slots * 16), let copy = commands.makeBlitCommandEncoder() else { return }
    let size = MTLSize(width: Self.slots, height: 1, depth: 1)
    copy.copy(from: note, sourceOffset: 0, sourceBytesPerRow: Self.slots * 16, sourceBytesPerImage: Self.slots * 16, sourceSize: size, to: knobs, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin())
    copy.endEncoding()
    if stir || !served {
      let (land, old, new, glow) = guardian.withLock { (self.land, grids[older], grids[newer], glows[spell]) }
      let meals = [(cooked, [knobs, old, noise, new]), (lit, [knobs, glow, land, clouds ?? clear, camp ?? clear]), (dim, [clouds ?? clear])]
      for (stove, meal) in zip(stoves, meals) {
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = meal.0
        d.colorAttachments[0].loadAction = .dontCare
        d.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: d) else { continue }
        encoder.setRenderPipelineState(stove)
        encoder.setFragmentTextures(meal.1, range: 0..<meal.1.count)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
      }
      served = true
    }
    commands.commit()
    if wait { commands.waitUntilCompleted() }
  }

  func depth(_ from: SIMD3<Double>, _ to: SIMD3<Double>) -> Double {
    let sheet = guardian.withLock { self.sheet }
    let fall = (to.y - from.y) / Double(light.scaleHeight), share = abs(fall) < 1e-4 ? 1 : (1 - exp(-fall)) / fall
    return sheet.depth(from, to) + Double(light.extinction) * exp(-from.y / Double(light.scaleHeight)) * share * simd_distance(from, to)
  }

  func cast(peaks: MTLTexture?) {
    let w = MistField.wide, h = MistField.deep
    let rough = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: w, height: h, mipmapped: false)
    rough.usage = .shaderRead
    let next = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 512, height: 576, mipmapped: false)
    next.usage = [.shaderRead, .shaderWrite]
    next.storageMode = .private
    let tall = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: 160, height: 160, mipmapped: false)
    tall.usage = .shaderRead
    guard let ground = device.makeTexture(descriptor: rough), let raw = device.makeTexture(descriptor: next), let out = device.makeTexture(descriptor: next), let plain = device.makeTexture(descriptor: tall),
      let cast = library.makeFunction(name: "mistCast"), let state = try? device.makeComputePipelineState(function: cast),
      let ease = library.makeFunction(name: "mistEase"), let second = try? device.makeComputePipelineState(function: ease),
      let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder()
    else { return }
    field.ground.withUnsafeBytes { ground.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 4) }
    var spots = [Float](repeating: 0, count: 160 * 160)
    for j in 0..<160 {
      for i in 0..<160 {
        let x = (Float(i) + 0.5) * 4 - 320, z = (Float(j) + 0.5) * 4 - 320
        let a = min(w - 1, max(0, Int((x - MistField.west) / 4))), b = min(h - 1, max(0, Int((z - MistField.north) / 4)))
        spots[j * 160 + i] = field.ground[b * w + a]
      }
    }
    spots.withUnsafeBytes { plain.replace(region: MTLRegionMake2D(0, 0, 160, 160), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 640) }
    var moon = SIMD4(light.moon, 0)
    encoder.setComputePipelineState(state)
    encoder.setTexture(peaks ?? plain, index: 0)
    encoder.setTexture(ground, index: 1)
    encoder.setTexture(raw, index: 2)
    encoder.setBytes(&moon, length: 16, index: 0)
    encoder.dispatchThreads(MTLSize(width: 512, height: 576, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    encoder.setComputePipelineState(second)
    encoder.setTexture(raw, index: 0)
    encoder.setTexture(out, index: 1)
    encoder.dispatchThreads(MTLSize(width: 512, height: 576, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    encoder.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
    guardian.withLock { land = out }
  }

  func blow(_ wind: SIMD2<Float>, dt: Double) {
    let w = SIMD2<Double>(wind) * dt
    drift += SIMD3(-w.x * 0.32 / 88, -w.y * 0.32 / 88, -0.10 * dt / 36)
    fine += SIMD3(-w.x * 0.44 / 27, -w.y * 0.44 / 27, -0.22 * dt / 13)
    for i in 0..<3 {
      drift[i] -= (drift[i] / 5).rounded(.down) * 5
      fine[i] -= fine[i].rounded(.down)
    }
  }

  private func company() -> [Float] {
    let w = MistField.wide, d = MistField.deep, r = 3
    var rows = [Float](repeating: 0, count: MistField.count), all = rows
    for j in 0..<d {
      var sum: Float = 0
      for i in 0..<(w + r) {
        if i < w { sum += field.mist[j * w + i] / max(0.05, field.height[j * w + i]) }
        if i > 2 * r { sum -= field.mist[j * w + i - 2 * r - 1] / max(0.05, field.height[j * w + i - 2 * r - 1]) }
        if i >= r { rows[j * w + i - r] = sum }
      }
    }
    for i in 0..<w {
      var sum: Float = 0
      for j in 0..<(d + r) {
        if j < d { sum += rows[j * w + i] }
        if j > 2 * r { sum -= rows[(j - 2 * r - 1) * w + i] }
        if j >= r { all[(j - r) * w + i] = sum / Float((2 * r + 1) * (2 * r + 1)) }
      }
    }
    return all
  }

  func post() {
    let w = MistField.wide, d = MistField.deep
    let next = guardian.withLock { (newer + 1) % 3 }
    var roof: Float = -20
    let lone = company()
    for k in 0..<MistField.count {
      let h = field.height[k], c = field.mist[k] / max(0.05, h) * MistField.ease(0.17, 0.38, lone[k]), tall = MistField.stand(h, c), top = field.ground[k] + tall
      pixels[k] = SIMD4(Float16(c), Float16(top), Float16(field.scarf[k]), Float16(tall))
      if c > 0.03 { roof = max(roof, top + tall * 0.7) }
      if field.scarf[k] > 0.02 { roof = max(roof, field.altitude + 9) }
    }
    pixels.withUnsafeBytes { grids[next].replace(region: MTLRegionMake2D(0, 0, w, d), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
    let fresh = field.sheet
    guardian.withLock {
      let gap = fresh.time - stamps.y
      older = gap > 0 && gap < 8 ? newer : next
      stamps = SIMD2(gap > 0 && gap < 8 ? stamps.y : fresh.time - 1, fresh.time)
      roofs = SIMD2(gap > 0 && gap < 8 ? roofs.y : roof, roof)
      newer = next
      sheet = fresh
    }
  }

  func kindle(_ lamps: [Lamp]) {
    let w = MistField.wide, d = MistField.deep
    for k in 0..<MistField.count { warm[k] = 0 }
    for lamp in lamps {
      let u = (lamp.at.x - MistField.west) / MistField.cell - 0.5, v = (lamp.at.z - MistField.north) / MistField.cell - 0.5
      let i = Int(u.rounded()), j = Int(v.rounded()), reach = min(6, Int(lamp.reach / MistField.cell) + 1)
      guard i > reach, j > reach, i < w - reach - 1, j < d - reach - 1 else { continue }
      let high = max(0, lamp.at.y - field.ground[j * w + i] - 4)
      for b in -reach...reach {
        for a in -reach...reach {
          let x = (Float(i + a) - u) * MistField.cell, z = (Float(j + b) - v) * MistField.cell, far = (x * x + z * z).squareRoot()
          let fall = max(0, 1 - far / (lamp.reach + 4))
          warm[(j + b) * w + i + a] += lamp.glow * fall * fall / (far * far + 14 + high * high) * 0.25
        }
      }
    }
    let part: Float16 = kindled ? 0.5 : 1
    for k in 0..<MistField.count { embers[k] = SIMD4(embers[k].x * (1 - part) + Float16(min(6, warm[k])) * part, 0, 0, 1) }
    kindled = !lamps.isEmpty
    let next = (spell + 1) % 3
    embers.withUnsafeBytes { glows[next].replace(region: MTLRegionMake2D(0, 0, w, d), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
    guardian.withLock { spell = next }
  }

  func aim(_ eye: simd_float4x4, near: Double, far: Double, tx: Double, ty: Double, time: Double, lamps: [Lamp], dither: Float = 0) {
    let at = SIMD3(eye.columns.3.x, eye.columns.3.y, eye.columns.3.z)
    let (sheet, stamps, roof) = guardian.withLock { (self.sheet, self.stamps, max(roofs.x, roofs.y)) }
    let blend = Float(min(1, max(0, (time - MistField.beat - stamps.x) / max(0.01, stamps.y - stamps.x))))
    values[0] = SIMD4(Float(near), Float(far), Float(tx), Float(ty))
    values[1] = SIMD4(eye.columns.0.x, eye.columns.0.y, eye.columns.0.z, blend)
    values[2] = SIMD4(eye.columns.1.x, eye.columns.1.y, eye.columns.1.z, sheet.altitude)
    values[3] = SIMD4(eye.columns.2.x, eye.columns.2.y, eye.columns.2.z, roof)
    values[4] = SIMD4(at, MistField.densest)
    values[5] = SIMD4(light.moon, dither)
    values[6] = SIMD4(light.moonTone, 1.5)
    values[7] = SIMD4(light.skyTone, light.dew)
    values[8] = SIMD4(light.warmTone, 1.2)
    values[9] = SIMD4(light.extinction * exp(-at.y / light.scaleHeight), light.scaleHeight, 0.09, light.shade)
    values[10] = SIMD4(light.hazeTone, light.squeezed ? 1 : 0)
    values[11] = SIMD4(Float(drift.x), Float(drift.y), Float(drift.z), Self.tear)
    let close = lamps.map { (simd_distance($0.at, at) / max(0.3, $0.power.squareRoot()), $0) }.filter { $0.0 < 160 }.sorted { $0.0 < $1.0 }.prefix(Self.most)
    values[12] = SIMD4(Float(fine.x), Float(fine.y), Float(fine.z), Float(close.count))
    for (i, entry) in close.enumerated() {
      let at = entry.1.at, sigma = max(sheet.strength(at), 0.6 * sheet.strength(at - SIMD3(0, 3, 0))) * MistField.densest + light.extinction * 0.2
      values[13 + i * 2] = SIMD4(entry.1.at, sigma)
      values[14 + i * 2] = SIMD4(entry.1.glow * 0.08, 0, 0, entry.1.reach)
    }
  }

  static let source = ProcessInfo.processInfo.environment["MIST_SHADER"].flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? mistShader

  static func weave(_ plan: [String: Any]) -> [String: Any] {
    var plan = plan
    var symbols = plan["symbols"] as? [String: Any] ?? [:], goals = plan["targets"] as? [String: Any] ?? [:], steps = plan["passes"] as? [String: Any] ?? [:]
    var order = plan["sequence"] as? [String] ?? []
    for name in maps { symbols[name] = ["type": "sampler2D"] }
    for (name, t) in targets {
      goals[name] = t.scale > 0 ? ["type": "color", "format": t.format, "scaleFactor": t.scale] : ["type": "color", "format": t.format, "size": "\(t.wide)x\(t.high)"]
    }
    let last = passes[passes.count - 1], lens = steps["lensFinalPass"] != nil
    var mine = [String]()
    for p in passes where !lens || p.name != last.name {
      steps[p.name] = ["draw": "DRAW_QUAD", "metalVertexShader": "mistVertex", "metalFragmentShader": p.shader, "inputs": p.inputs, "outputs": ["color": p.target]] as [String: Any]
      mine.append(p.name)
    }
    for (name, wanted) in ["lensFinalPass": last.inputs.keys.filter { $0.hasPrefix("mist") && $0.hasSuffix("Map") || $0 == "mistSpan" }, "lensBrightPass": ["mistWholeMap", "mistKeyMap"], "lensPrimePass": ["mistWholeMap", "mistKeyMap"]] {
      guard var step = steps[name] as? [String: Any], var inputs = step["inputs"] as? [String: Any] else { continue }
      for map in wanted { inputs[map] = map }
      step["inputs"] = inputs
      steps[name] = step
    }
    let after = order.firstIndex(of: "lensSoftenPass") ?? order.firstIndex { $0.hasSuffix("ScenePass") } ?? order.count - 1
    order.insert(contentsOf: mine, at: after + 1)
    (plan["symbols"], plan["targets"], plan["passes"], plan["sequence"]) = (symbols, goals, steps, order)
    return plan
  }

  static var plain: [String: Any] {
    weave([
      "sequence": ["mistScenePass"], "symbols": [String: Any](),
      "targets": ["sceneT": ["type": "color", "format": "rgba16f", "scaleFactor": 1.0], "depthT": ["type": "depth", "format": "depth32f"]],
      "passes": [
        "mistScenePass": [
          "draw": "DRAW_SCENE", "inputs": [String: Any](), "outputs": ["color": "sceneT", "depth": "depthT"],
          "colorStates": ["clear": true, "clearColor": "sceneBackground"], "depthStates": ["clear": true],
        ]
      ],
    ])
  }
}
#endif
