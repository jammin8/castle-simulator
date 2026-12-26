import Foundation

@main
struct WeatherChecks {
  static func check(_ ok: Bool, _ text: @autoclosure () -> String) {
    if !ok {
      print("FAIL", text())
      exit(1)
    }
  }

  static func span<V: SIMD>(_ v: V) -> Double where V.Scalar == Double { (v * v).sum().squareRoot() }

  static func same(_ a: WeatherState, _ b: WeatherState, _ limit: Double) -> Bool {
    let pairs = [
      (a.rain, b.rain), (a.wind.x, b.wind.x), (a.wind.y, b.wind.y), (a.gust, b.gust), (a.fog, b.fog),
      (a.cloudCover, b.cloudCover), (a.cloudBase, b.cloudBase), (a.wetness, b.wetness),
      (a.puddles, b.puddles), (a.temperature, b.temperature), (a.moonlight, b.moonlight), (a.flash, b.flash),
    ]
    return pairs.allSatisfy { abs($0 - $1) < limit } && a.strike == b.strike
  }

  static func night(_ length: Double, _ seeds: UInt64) {
    var low = [Double](repeating: .infinity, count: 14), high = [Double](repeating: -.infinity, count: 14)
    var bolts = 0, thunders = 0, quickest = SIMD3<Double>.zero, delays = [Double]()
    let names = [
      "rain", "wind", "gust", "fog", "cover", "base", "wet", "puddles", "temp", "moon", "flash", "sight",
      "footing", "fire",
    ]
    var strikesPer = 0.0, shut = [0.0, 0.0], flips = 0, bearings = Set<Int>()
    for seed in 0..<seeds {
      let w = Weather(seed: seed, length: length)
      var before = SIMD3(w.sight(), w.footing(), w.fireSpread())
      var opened = [true, true], downpour = 0.0, brightAfter = 0.0, wettest = 0.0, soaked = false, last: SIMD3<Double>? = nil
      var foggy = 0.0, previous = w.state, pending = [Double](), boltTime = 0.0
      let ear = SIMD3<Double>(0, 20, 60)
      for i in 1...Int(length * 60) {
        w.step(1 / 60)
        let s = w.state
        let now = SIMD3(w.sight(), w.footing(), w.fireSpread())
        let move = (now - before) * 60
        for k in 0..<3 { quickest[k] = max(quickest[k], abs(move[k])) }
        before = now
        let values = [
          s.rain, span(s.wind), s.gust, s.fog, s.cloudCover, s.cloudBase, s.wetness, s.puddles,
          s.temperature, s.moonlight, s.flash, now.x, now.y, now.z,
        ]
        for k in values.indices {
          check(values[k].isFinite, "\(names[k]) finite")
          low[k] = min(low[k], values[k])
          high[k] = max(high[k], values[k])
        }
        check(abs(s.rain - previous.rain) < 0.01, "rain jump seed \(seed) at \(w.elapsed)")
        check(span(s.wind - previous.wind) < 0.06, "wind jump seed \(seed)")
        check(abs(s.cloudCover - previous.cloudCover) < 0.004, "cover jump seed \(seed)")
        check(abs(s.moonlight - previous.moonlight) < 0.01, "moon jump seed \(seed)")
        check(abs(s.flash - previous.flash) < 0.2, "flash jump seed \(seed)")
        previous = s
        if s.rain > 0.7 { downpour += 1 / 60 }
        if s.rain > 0.5 { soaked = true }
        if soaked && s.moonlight > 0.5 && s.rain < 0.1 { brightAfter += 1 / 60 }
        if i % 60 == 0 {
          for (k, c) in [w.crossing(height: 42, shelter: 0.3), w.crossing(height: 4, shelter: 0.6, stream: true)].enumerated() {
            check(c.visibility >= 0.25 && c.visibility <= 1 && c.grip >= 0.5 && c.grip <= 1, "crossing range")
            check(c.danger >= 0 && c.danger <= 1 && c.rockfall >= 0 && c.rockfall <= 1 && c.cold >= 0 && c.cold <= 1, "crossing risk")
            if !c.open { shut[k] += 1 / length }
            if c.open != opened[k] { flips += 1 }
            opened[k] = c.open
          }
        }
        if s.fog > 0.4 { foggy += 1 / 60 }
        wettest = max(wettest, s.wetness)
        if s.strike != last, let p = s.strike {
          bolts += 1
          boltTime = w.elapsed
          bearings.insert(Int((atan2(p.x, p.z) + .pi) / .pi * 4))
          pending.append(boltTime + span(p - ear) / Weather.soundSpeed)
        }
        last = s.strike
        if let t = w.thunder(at: ear) {
          thunders += 1
          delays.append(t.delay)
          check(!pending.isEmpty && abs(w.elapsed - pending.removeFirst()) < 0.04, "thunder timing seed \(seed) step \(i)")
        }
      }
      check(downpour > length * 0.03, "seed \(seed) has downpour \(downpour)")
      check(brightAfter > length * 0.015, "seed \(seed) has a moonlit break \(brightAfter)")
      check(foggy > length * 0.05, "seed \(seed) has fog \(foggy)")
      check(wettest > 0.75, "seed \(seed) gets wet")
    }
    strikesPer = Double(bolts) / Double(seeds)
    print("night of", length, "seconds,", seeds, "seeds")
    for k in names.indices { print(String(format: "%@ %.3f ... %.3f", names[k], low[k], high[k])) }
    for k in [0, 2, 3, 4, 6, 7, 9, 10] { check(low[k] >= 0 && high[k] <= 1, "\(names[k]) range") }
    check(low[11] >= 0.6 && high[11] <= 1 && high[11] - low[11] > 0.2, "sight range")
    check(low[12] >= 0.8 && high[12] <= 1 && high[12] - low[12] > 0.1, "footing range")
    check(low[13] >= 0 && high[13] <= 1 && high[13] - low[13] > 0.3, "fire range")
    check(quickest.x < 0.03 && quickest.y < 0.01 && quickest.z < 0.06, "gradual \(quickest)")
    print("fastest change per second", quickest)
    print("strikes per battle", strikesPer, "thunders", thunders, "delay", delays.min()!, delays.max()!)
    print("ridge shut", shut[0] / Double(seeds), "gully shut", shut[1] / Double(seeds), "changes per night", Double(flips) / Double(seeds))
    check(shut[0] / Double(seeds) > 0.03 && shut[0] / Double(seeds) < 0.45 && shut[1] < shut[0], "storms close the ridge for part of the night")
    check(Double(flips) / Double(seeds) < 12, "routes do not flap")
    check(length < 1000 || bearings.count >= 8, "strikes on all sides")
  }

  static func main() {
    night(360, 200)
    night(3000, 24)

    for seed: UInt64 in [1, 7, 2026] {
      let reference = Weather(seed: seed)
      for _ in 0..<(240 * 60) { reference.step(1 / 60) }
      for rate in [24.0, 30, 144, 7] {
        let w = Weather(seed: seed)
        for _ in 0..<Int(240 * rate) { w.step(1 / rate) }
        check(same(w.state, reference.state, 1e-7), "rate \(rate) seed \(seed)")
        check(abs(w.sight() - reference.sight()) < 1e-9, "sight rate \(rate)")
      }
      let hop = Weather(seed: seed)
      hop.step(240)
      check(same(hop.state, reference.state, 1e-7), "single hop")
      let kept = Weather(try! JSONDecoder().decode(WeatherSave.self, from: JSONEncoder().encode(reference.save)))
      check(kept.state == reference.state && kept.sight() == reference.sight(), "save")
      let promised = reference.crossing(height: 40, ahead: 60)
      hop.step(60)
      let met = hop.crossing(height: 40)
      check(abs(promised.danger - met.danger) < 1e-9 && abs(promised.visibility - met.visibility) < 1e-9 && promised.open == met.open, "crossing forecast")
      let early = Weather(seed: seed)
      check(same(early.forecast(240), reference.state, 1e-7), "forecast")
      early.step(90)
      early.reset()
      check(early.state == Weather(seed: seed).state, "reset")
      for _ in 0..<(240 * 60) { early.step(1 / 60) }
      check(early.state == reference.state, "replay")
    }
    var driest = 1.0, dustiest = 0.0
    for seed in UInt64(1)...12 {
      let w = Weather(seed: seed)
      for _ in 0..<3000 {
        w.step(1)
        let d = w.state.dryness
        check(d >= 0 && d <= 1, "dryness range")
        if w.state.rain > 0.17 { check(d == 0, "rain kills dust") }
        driest = min(driest, d)
        dustiest = max(dustiest, d)
      }
    }
    check(driest == 0, "ground gets wet")
    print("dryness", driest, dustiest)
    var gap = 0.0, worst = 0.0, samples = 0.0, dryFlash = 0, planned = 0
    for seed in UInt64(1)...40 {
      let list = (0..<5).map { Double((seed &* 7919 &+ UInt64($0) &* 104729) % 101) / 100 }
      let w = Weather(seed: seed, length: 3000, storm: list)
      var before = w.state, own = 0.0, last: SIMD3<Double>? = nil
      for i in 1...30000 {
        w.step(0.1)
        let s = w.state
        check(abs(s.rain - before.rain) < 0.02 && abs(s.cloudCover - before.cloudCover) < 0.01, "planned jump \(seed) \(w.elapsed)")
        if let place = s.strike, place != last {
          last = place
          planned += 1
          if s.rain < 0.15 { dryFlash += 1 }
        }
        own += abs(s.rain - list[min(4, i / 6000)]) / 30000
        before = s
        if i == 14000 {
          let kept = Weather(w.save)
          check(kept.state == w.state && kept.storm == w.storm, "planned save")
        }
      }
      gap += own
      samples += 1
      worst = max(worst, own)
    }
    print("planned storm: mean gap", gap / samples, "worst night", worst, "strikes a night", Double(planned) / samples, "in little rain", dryFlash)
    check(gap / samples < 0.12 && worst < 0.2, "rain follows the plan")
    let calm = Weather(seed: 4, storm: [0, 0, 0, 0, 0])
    for _ in 0..<3000 { calm.step(1); check(calm.state.rain == 0 && calm.state.strike == nil, "calm plan stays dry") }
    let old = try! JSONDecoder().decode(WeatherSave.self, from: Data(#"{"seed":3,"length":3000,"elapsed":50,"heard":0}"#.utf8))
    check(Weather(old).elapsed == 50, "old save")
    let a = Weather(seed: 1), b = Weather(seed: 2)
    a.step(100)
    b.step(100)
    check(a.state != b.state, "seeds differ")
    let clock = ContinuousClock()
    let w = Weather(seed: 3)
    let cost = clock.measure { for _ in 0..<21600 { w.step(1 / 60) } }
    print("step cost", cost / 21600)
    let story = Weather(seed: 7)
    for _ in 0...25 {
      let s = story.state, c = story.crossing(height: 42)
      print(String(format: "%4.0f rain %.2f wind %4.1f fog %.2f cover %.2f base %.0f moon %.2f dawn %.2f wet %.2f pud %.2f sight %.2f foot %.2f fire %.2f ridge %@ %.2f", story.elapsed, s.rain, span(s.wind), s.fog, s.cloudCover, s.cloudBase, s.moonlight, s.dawn, s.wetness, s.puddles, story.sight(), story.footing(), story.fireSpread(), c.open ? "open" : "shut", c.danger))
      story.step(120)
    }
    print("Weather checks passed")
  }
}
