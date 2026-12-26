import Foundation

struct WeatherState: Equatable {
  var rain = 0.0
  var wind = SIMD2<Double>(3, 1)
  var gust = 0.0
  var fog = 0.4
  var cloudCover = 0.4
  var cloudBase = 160.0
  var wetness = 0.25
  var puddles = 0.1
  var temperature = 7.0
  var moonlight = 0.8
  var dawn = 0.0
  var flash = 0.0
  var strike: SIMD3<Double>? = nil

  var dryness: Double {
    let t = min(1, max(0, (0.55 - wetness) / 0.45))
    return t * t * (3 - 2 * t) * (1 - min(1, rain * 6))
  }
}

struct Thunder: Equatable {
  var position: SIMD3<Double>
  var delay: Double
  var gain: Double
  var near: Bool
}

struct Crossing: Equatable {
  var visibility: Double
  var grip: Double
  var wind: Double
  var cold: Double
  var rockfall: Double
  var danger: Double
  var open: Bool
}

struct WeatherSave: Codable, Equatable {
  var seed: UInt64
  var length: Double
  var elapsed: Double
  var heard: Int
  var storm: [Double]?
}

final class Weather {
  static let soundSpeed = 343.0
  static let strongestWind = 14.0

  var state = WeatherState()
  private(set) var elapsed = 0.0

  private struct Front {
    var start, build, hold, ease, power: Double
  }

  private struct Strike {
    var time: Double
    var position: SIMD3<Double>
  }

  private struct Ground {
    var wetness = 0.25
    var puddles = 0.1
    var fog = 0.55
    var chill = 0.0
    var haze = 0.4
    var peril = 0.1
  }

  private static let grid = 0.25
  let length: Double
  let storm: [Double]
  private let seed: UInt64
  private let slow: Double
  private let heading: Double
  private var fronts = [Front]()
  private var strikes = [Strike]()
  private var ground = [Ground()]
  private var frontDice: Dice
  private var plan = [(Double, Double, Double, Double, Double)]()
  private var strikeDice: Dice
  private var nextStrike = 20.0
  private var heard = 0

  init(seed: UInt64, length: Double = 3000, storm: [Double] = []) {
    self.seed = seed
    self.storm = storm.map { $0.isFinite ? Self.clamp($0) : 0 }
    self.length = max(60, length)
    slow = min(2.8, max(1, (self.length / 360).squareRoot()))
    var dice = Dice(seed &+ 11)
    heading = 0.35 + (dice.next() - 0.5) * 1.1
    frontDice = Dice(seed &+ 23)
    strikeDice = Dice(seed &+ 37)
    func near(_ middle: Double, _ spread: Double) -> Double { middle + (frontDice.next() - 0.5) * 2 * spread }
    plan = [
      (near(0.075, 0.02), near(0.055, 0.01), near(0.035, 0.01), near(0.055, 0.01), near(0.56, 0.08)),
      (near(0.270, 0.02), near(0.075, 0.01), near(0.060, 0.015), near(0.065, 0.01), near(0.80, 0.06)),
      (near(0.505, 0.02), near(0.080, 0.01), near(0.110, 0.02), near(0.070, 0.01), near(0.97, 0.03)),
      (near(0.805, 0.015), near(0.040, 0.006), near(0.030, 0.01), near(0.050, 0.006), near(0.62, 0.08)),
    ]
    state = sample(0)
  }

  convenience init(_ save: WeatherSave) {
    self.init(seed: save.seed, length: save.length, storm: save.storm ?? [])
    elapsed = save.elapsed
    state = sample(elapsed)
    heard = min(save.heard, strikes.count)
  }

  var save: WeatherSave { WeatherSave(seed: seed, length: length, elapsed: elapsed, heard: heard, storm: storm.isEmpty ? nil : storm) }

  func reset() {
    elapsed = 0
    heard = 0
    state = sample(0)
  }

  func step(_ dt: Double) {
    guard dt > 0, dt.isFinite else { return }
    elapsed += dt
    state = sample(elapsed)
  }

  func forecast(_ ahead: Double) -> WeatherState {
    sample(elapsed + max(0, ahead))
  }

  func sight() -> Double {
    let g = settled(elapsed)
    return 1 - 0.4 * Self.clamp(g.haze)
  }

  func arrowDrift() -> SIMD2<Double> {
    breeze(elapsed) * 0.07
  }

  func footing() -> Double {
    let g = settled(elapsed)
    return 1 - 0.2 * Self.clamp(0.45 * g.wetness + 0.55 * g.puddles)
  }

  func fireSpread() -> Double {
    let g = settled(elapsed)
    let dry = 1 - Self.ease(0.15, 0.95, g.wetness)
    return Self.clamp(dry * (0.5 + 0.5 * Self.span(breeze(elapsed)) / Self.strongestWind))
  }

  func crossing(height: Double, shelter: Double = 0.3, stream: Bool = false, ahead: Double = 0) -> Crossing {
    let time = elapsed + max(0, ahead)
    let g = settled(time)
    let cover = Self.clamp(shelter)
    let level = Self.ease(4, 46, height)
    let cloud = Self.ease(0.45, 0.85, front(time)) * Self.ease(22, 40, height)
    let blow = Self.span(breeze(time)) * (1 + 0.8 * level) * (1 - 0.5 * cover)
    let murk = Self.clamp(g.haze * (1 - 0.35 * level) + 0.75 * cloud)
    let danger = Self.clamp(
      g.peril * (0.62 + 0.38 * level) * (1.12 - 0.42 * cover) + 0.10 * cloud + 0.12 * g.wetness * level
        + (stream ? 0.38 * g.puddles * g.puddles : 0))
    return Crossing(
      visibility: 1 - 0.72 * murk, grip: 1 - 0.5 * Self.clamp(0.75 * g.wetness + 0.25 * g.puddles), wind: blow,
      cold: Self.clamp((6 - (7.5 - 4.5 * g.chill - 0.0065 * height) + blow * 0.22) / 9),
      rockfall: Self.clamp(g.wetness * g.puddles * level * 0.9 + 0.35 * cloud * g.wetness), danger: danger,
      open: danger < 0.72)
  }

  func thunder(at listener: SIMD3<Double>) -> Thunder? {
    guard heard < strikes.count, strikes[heard].time <= elapsed else { return nil }
    let bolt = strikes[heard]
    let distance = Self.span(bolt.position - listener)
    let delay = distance / Self.soundSpeed
    guard elapsed - bolt.time >= delay else { return nil }
    heard += 1
    return Thunder(
      position: bolt.position, delay: delay, gain: min(1, 190 / max(190, distance)), near: distance < 340)
  }

  private func sample(_ time: Double) -> WeatherState {
    prepare(time)
    let g = settled(time)
    let storm = front(time)
    var s = WeatherState()
    s.rain = rain(time)
    s.wind = breeze(time)
    let speed = Self.span(s.wind) / Self.strongestWind
    let surge = 0.6 * noise(time / 2.7, 3) + 0.4 * noise(time / 1.1, 4)
    s.gust = Self.clamp(Self.ease(0.35, 0.9, surge) * (0.25 + 0.95 * speed))
    s.fog = g.fog
    s.cloudCover = Self.clamp(0.33 + 0.58 * storm + 0.16 * (noise(time / (31 * slow), 5) - 0.5))
    s.cloudBase = 168 - 48 * storm + 12 * (noise(time / (40 * slow), 6) - 0.5)
    s.wetness = g.wetness
    s.puddles = g.puddles
    s.temperature = 7.5 - 4.5 * g.chill + 0.8 * (noise(time / 60, 7) - 0.5) - 1.8 * Self.clamp(time / length) + 1.2 * daybreak(time)
    let gap = Self.ease(0.22, 0.62, noise(time / (19 * slow), 8))
    s.moonlight = Self.clamp((1 - Self.ease(0.12, 0.78, storm)) * (0.62 + 0.38 * gap))
    s.dawn = daybreak(time)
    for bolt in strikes.reversed() where bolt.time <= time {
      let age = time - bolt.time
      if age < 3.4 {
        s.flash = Self.pulse(age) * Self.clamp((3.4 - age) / 0.8)
        s.strike = bolt.position
      }
      break
    }
    return s
  }

  private static func pulse(_ age: Double) -> Double {
    let first = ease(0, 0.16, age) * exp(-max(0, age - 0.16) * 3.2)
    let second = 0.55 * ease(0.52, 0.72, age) * exp(-max(0, age - 0.72) * 1.9)
    return min(1, max(first, second))
  }

  private func prepare(_ time: Double) {
    while fronts.count < plan.count {
      let f = plan[fronts.count]
      fronts.append(Front(start: f.0 * length, build: f.1 * length, hold: f.2 * length, ease: f.3 * length, power: f.4))
    }
    while let last = fronts.last, last.start + last.build + last.hold + last.ease < time + length * 0.2 {
      let start = max(length * 1.12, last.start + last.build + last.hold + last.ease + length * (0.12 + 0.1 * frontDice.next()))
      fronts.append(
        Front(
          start: start, build: length * 0.08, hold: length * 0.05, ease: length * 0.08, power: 0.4 + 0.25 * frontDice.next()))
    }
    while nextStrike <= time {
      let at = nextStrike
      let chance = strikeDice.next(), turn = strikeDice.next(), reach = strikeDice.next()
      if front(at) > 0.5 + 0.12 * chance {
        let angle = (turn - 0.5) * 2 * .pi
        let distance = 190 + 390 * reach * reach.squareRoot()
        strikes.append(Strike(time: at, position: SIMD3(sin(angle) * distance, 0, -cos(angle) * distance)))
      }
      nextStrike = at + 10 + 15 * strikeDice.next()
    }
    let needed = Int(time / Self.grid) + 2
    while ground.count < needed {
      var g = ground[ground.count - 1]
      let t = Double(ground.count) * Self.grid
      let fall = rain(t)
      let calm = 1 - 0.85 * Self.clamp(Self.span(breeze(t)) / Self.strongestWind)
      func follow(_ value: inout Double, _ goal: Double, _ rise: Double, _ fallTime: Double) {
        value += (goal - value) * (1 - exp(-Self.grid / (slow * (goal > value ? rise : fallTime))))
      }
      follow(&g.wetness, min(1, fall * 1.5), 22, 95)
      follow(&g.puddles, min(1, fall * 1.25), 46, 120)
      let mist = calm * (0.28 + 0.75 * g.wetness) * (0.62 + 0.76 * noise(t / (33 * slow), 9))
      follow(&g.fog, Self.clamp(mist), 16, 20)
      follow(&g.chill, front(t), 30, 70)
      follow(&g.haze, Self.clamp(0.62 * fall + 0.68 * g.fog), 9, 9)
      let force = Self.clamp(Self.span(breeze(t)) / Self.strongestWind)
      follow(&g.peril, Self.clamp(0.52 * fall + 0.62 * force * force + 0.12 * front(t)), 26, 48)
      ground.append(g)
    }
  }

  private func settled(_ time: Double) -> Ground {
    prepare(time)
    let place = max(0, time) / Self.grid
    let i = min(ground.count - 2, Int(place))
    let f = place - Double(i)
    let a = ground[i], b = ground[i + 1]
    func mix(_ path: KeyPath<Ground, Double>) -> Double {
      a[keyPath: path] + (b[keyPath: path] - a[keyPath: path]) * f
    }
    return Ground(
      wetness: mix(\.wetness), puddles: mix(\.puddles), fog: mix(\.fog), chill: mix(\.chill),
      haze: mix(\.haze), peril: mix(\.peril))
  }

  private func planned(_ time: Double) -> Double {
    let watch = time * Double(storm.count) / length
    var level = storm[0]
    for k in 1..<max(1, storm.count) {
      level += (storm[k] - storm[k - 1]) * Self.ease(Double(k) - 0.2, Double(k) + 0.2, watch)
    }
    return Self.clamp(level * (0.90 + 0.20 * noise(time / (28 * slow), 12)))
  }

  private func front(_ time: Double, lag: Double = 0) -> Double {
    if !storm.isEmpty {
      return lag > 0 ? planned(time) : max(planned(time), planned(time + 0.1 * length / Double(storm.count)))
    }
    var strongest = 0.0
    for f in fronts {
      let begin = f.start + f.build * lag
      let peak = f.start + f.build
      let end = peak + f.hold
      let rise = Self.ease(begin, peak, time)
      let fall = 1 - Self.ease(end, end + f.ease * (1 - 0.35 * lag), time)
      strongest = max(strongest, f.power * rise * fall)
    }
    return strongest
  }

  private func daybreak(_ time: Double) -> Double {
    Self.ease(0.45, 1, time / length)
  }

  private func rain(_ time: Double) -> Double {
    let body = front(time, lag: 0.45)
    let squall = 0.70 + 0.30 * Self.ease(0.25, 0.75, noise(time / (7.5 * slow), 1))
    return Self.clamp(body * squall * (storm.isEmpty ? 1.05 : 1.16))
  }

  private func breeze(_ time: Double) -> SIMD2<Double> {
    let storm = front(time)
    let speed = 2.2 + 8.6 * storm + 2.6 * noise(time / (13 * slow), 2)
    let angle = heading + 0.85 * storm + 0.7 * (noise(time / (47 * slow), 10) - 0.5)
    return SIMD2(cos(angle), sin(angle)) * min(Self.strongestWind, speed)
  }

  private func noise(_ x: Double, _ channel: UInt64) -> Double {
    let cell = floor(x)
    let f = x - cell
    let u = f * f * f * (f * (f * 6 - 15) + 10)
    func value(_ i: Double) -> Double {
      var dice = Dice(seed &+ channel &* 0x9E37_79B9 &+ UInt64(bitPattern: Int64(i)) &* 0xD1B5_4A32_D192_ED03)
      return dice.next()
    }
    let a = value(cell), b = value(cell + 1)
    return a + (b - a) * u
  }

  private static func span<V: SIMD>(_ v: V) -> Double where V.Scalar == Double { (v * v).sum().squareRoot() }

  private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }

  private static func ease(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = clamp((x - a) / (b - a))
    return t * t * (3 - 2 * t)
  }

  private struct Dice {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> Double {
      state &+= 0x9E37_79B9_7F4A_7C15
      var z = state
      z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
      z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
      return Double((z ^ (z >> 31)) >> 11) / 9_007_199_254_740_992
    }
  }
}
