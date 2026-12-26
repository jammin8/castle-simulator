import Foundation

let w = CommandLine.arguments
let seed = UInt64(w[1])!, attacker = w[2] != "D", at = Double(w[3])!, on = Double(w[4])!

final class Sky { var it: Weather?; var state: WeatherState { it!.state } }
func plan() -> Nightfall { Muster.plan(seed: seed, attacker: attacker, difficulty: 1, beginning: 0, history: Nightfall.History(), watching: false) }
func sky(_ s: Siege) -> Weather { Weather(seed: s.start.seed, length: s.start.tuning.length, storm: s.start.storm) }
func whole(_ s: Siege) -> (Siege.Save, [String: Any]) {
  let data = try! s.save()
  return (try! JSONDecoder().decode(Siege.Save.self, from: data), try! JSONSerialization.jsonObject(with: data) as! [String: Any])
}
func differ(_ a: Any, _ b: Any, _ path: String, _ out: inout [String]) {
  guard out.count < 40 else { return }
  if let x = a as? [String: Any], let y = b as? [String: Any] {
    for k in Set(x.keys).union(y.keys).sorted() {
      if let p = x[k], let q = y[k] { differ(p, q, path + "." + k, &out) } else { out.append(path + "." + k + " only on one side") }
    }
  } else if let x = a as? [Any], let y = b as? [Any] {
    if x.count != y.count { out.append("\(path) count \(x.count) against \(y.count)") } else { for i in x.indices { differ(x[i], y[i], path + "[\(i)]", &out) } }
  } else if !(a as AnyObject).isEqual(b) { out.append("\(path) \(String("\(a)".prefix(40))) against \(String("\(b)".prefix(40)))") }
}
func open(_ s: [String: Any]) -> [String: Any] {
  var s = s
  if let m = s["modules"] as? [Any] {
    s["modules"] = m.map { one -> Any in
      guard let t = one as? String, let d = Data(base64Encoded: t), let j = try? JSONSerialization.jsonObject(with: d) else { return one }
      return j
    }
  }
  return s
}

let s1 = Sky(), first = Muster(plan(), sky: { s1.state })
s1.it = sky(first.siege)
let one = first.siege
one.spectating = true
func run(_ s: Siege, _ k: Sky, to: Double) { while s.winner == nil, s.clock < to { for _ in 0..<6 { s.tick() }; k.it!.step(s.clock - k.it!.elapsed); _ = s.drain() } }
run(one, s1, to: at * 60)
let file = URL(fileURLWithPath: "/tmp/qa-keep/night-\(seed).json")
try? FileManager.default.removeItem(at: file)
let saver = NightKeeper(file)
var costs: [Double] = []
for _ in 0..<12 { saver.keep(first, s1.it!.save, attacker: attacker, watching: false, difficulty: 1); costs.append(saver.spent); saver.finish() }
let bytes = (try? Data(contentsOf: file))?.count ?? 0
let s2 = Sky(), keeper = NightKeeper(file)
let loading = Date()
keeper.open { p, save in try Muster(p, resuming: save, sky: { s2.state }) }
do {
  guard let night = keeper.take() else { print("REFUSED"); exit(1) }
  s2.it = night.sky
  let two = night.muster.siege
  let took = Date().timeIntervalSince(loading)
  two.spectating = true
  var now: [String] = []
  differ(open(whole(one).1), open(whole(two).1), "", &now)
  print("seed \(seed) \(w[2]) minute \(at): save \(bytes / 1024) KB, main thread ms \(costs.map { String(format: "%.1f", $0) }.joined(separator: " ")), load \(Int(took * 1000)) ms, differences right after loading \(now.count)")
  for d in now.prefix(12) { print("    " + d) }
  var step = at
  while step < at + on, one.winner == nil {
    step += 0.25
    run(one, s1, to: step * 60); run(two, s2, to: step * 60)
    var far = 0.0, hp = 0.0
    for (a, b) in zip(one.units, two.units) { far = max(far, hypot(a.x - b.x, a.z - b.z)); hp = max(hp, abs(a.hp - b.hp)) }
    if far > 0.001 || hp > 0.0001 || step >= at + on || one.winner != nil {
      print(String(format: "    minute %.2f: greatest distance between the two nights %.3f m, greatest difference of health %.4f; ended %@ / %@", step, far, hp, "\(one.winner.map { "\($0)" } ?? "-")", "\(two.winner.map { "\($0)" } ?? "-")"))
      if far > 0.001 || hp > 0.0001 {
        var then: [String] = []
        differ(open(whole(one).1), open(whole(two).1), "", &then)
        for d in then.prefix(8) { print("      " + d) }
        if step < at + on - 1 { step = at + on - 0.25 } 
      }
    }
  }
} catch { print("seed \(seed) \(w[2]) minute \(at): LOADING REFUSED: \(error)") }
