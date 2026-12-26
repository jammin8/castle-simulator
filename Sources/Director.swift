import Foundation

final class Director {
  typealias Pose = (x: Double, z: Double, angle: Double, pitch: Double, distance: Double)
  enum Scale: Int { case wide, wall, close }

  struct Body {
    var id: Int
    var attacker: Bool
    var x: Double
    var z: Double
    var hp = 1.0
    var kind = 0
    var target: Int?
    var reload = 0.0
    var tail = false
    var tale: String?
    var y = 0.0
    var size = 2.0
    var up = 0.0
    var wall: Int?
    var routed = false
  }

  struct Opening {
    var key: String
    var x: Double
    var z: Double
    var width: Double
    var health: Double
    var breach = false
    var ramp = false
  }

  struct Arrival {
    var key: String
    var attacker: Bool
    var x: Double
    var z: Double
    var at: Double
    var cast: Int?
  }

  struct Scene {
    var token: Int
    var clock = 0.0
    var bodies = [Body]()
    var openings = [Opening]()
    var arrivals = [Arrival]()
    var prize = (x: 0.0, z: -70.0)
    var capture = 0.0
    var last = (host: false, guard: false)
    var winner: Bool?
    var tales = [Moment]()
    private var places = [Int: Int]()

    init(token: Int, clock: Double, bodies: [Body], openings: [Opening]) {
      self.token = token
      self.clock = clock
      self.bodies = bodies
      self.openings = openings
      for (i, b) in bodies.enumerated() { places[b.id] = i }
    }

    func body(_ id: Int) -> Body? { places[id].map { bodies[$0] } }
  }

  struct Moment {
    var post: SIMD3<Double>?
    var kind: String
    var key: String
    var x: Double
    var z: Double
    var eta: Double
    var weight: Double
    var cast: [Int] = []
    var y = 0.0
    var size = 0.0
    var up = 0.0
  }

  enum Mode { case watch, council, approach }

  struct Mark {
    var kind: String
    var x: Double
    var z: Double
    var at: Double
    var weight: Double
    init(_ kind: String, x: Double, z: Double, at: Double = 0, weight: Double = 1) {
      self.kind = kind
      self.x = x
      self.z = z
      self.at = at
      self.weight = weight
    }
  }

  private struct Leg {
    var from: Pose
    var to: Pose
    var began: Double
    var travel: Double
    var linger: Double
    var bump: Double
    var early: Bool
    var drift: Double
  }

  private struct Take {
    var moment: Moment
    var scale: Scale
    var pose: Pose
    var drift: Double
    var push: Double
    var began: Double
    var length: Double
    var lead: Double
    var lens = 48.0
    var way = (x: 0.0, z: 0.0)
    var post: SIMD3<Double>?
    var loft = 0.0
    var rack: (x: Double, z: Double)?
    var hold = 0.0
    var low = false
  }

  private struct Track {
    var x: Double
    var z: Double
    var vx = 0.0
    var vz = 0.0
    var y = 0.0
    var vy = 0.0
  }

  private struct Cue {
    var kind: String
    var x: Double
    var z: Double
    var weight: Double
    var time: Double
  }

  private(set) var mode = Mode.watch
  private(set) var settled = false
  var crowd = [(x: Double, z: Double)]()
  private(set) var tempo = 1.0
  private(set) var lens = 48.0
  private(set) var sway = (yaw: 0.0, pitch: 0.0, roll: 0.0)
  private(set) var sharp = (x: 0.0, y: 1.4, z: 9.0)
  var portrait: Bool { take.map { $0.scale == .close && !$0.moment.cast.isEmpty } ?? false }
  private(set) var kind = "opening"
  private(set) var scale = Scale.wide
  private(set) var cuts = 0
  private(set) var glides = 0
  var terrain: (_ x: Double, _ z: Double) -> Double = { Site.height($0, $1) } {
    didSet { relief = [] }
  }
  var masses: ((_ x: Double, _ z: Double) -> Double)?
  static let idle = 60.0
  static let nearest = 18.0
  static let shortest = 6.0
  static let longest = 45.0
  static let patience = 20.0

  private static let cell = 2.5
  private static let columns = 209
  private static let rows = 185
  private static let corner = (x: -260.0, z: -290.0)
  private var relief = [Double]()
  private var smooth = [Double]()
  private var token = Int.min
  private var last = -Double.infinity
  private var sim = 0.0
  private var rate = 1.0
  private var sampled = 0.0
  private var tracks = [Int: Track]()
  private var gates = [Double]()
  private var wear = [Double]()
  private var blows = [Int: Double]()
  private var struck = [Int: Double]()
  private var visited = [Site.Side: Double]()
  private var met = [String: Double]()
  private var capture = 0.0
  private var swing = 0.0
  private var cues = [Cue]()
  private var touched = -Double.infinity
  private var held: Pose = (0, 9, 0.35, 0.5, 92)
  private var from: Pose?
  private var blendStart = 0.0
  private var blendLength = 0.0
  private var take: Take?
  private var aim = (x: 0.0, z: 9.0, vx: 0.0, vz: 0.0)
  private var lift = (value: 0.0, speed: 0.0)
  private var history = [(key: String, scale: Scale, time: Double, x: Double, z: Double, angle: Double)]()
  private var considered = -Double.infinity
  private var slowed = -Double.infinity
  private var slowAt = -Double.infinity
  private var serial = 0
  private var returning = false
  private var marks = [Mark]()
  private var leg: Leg?
  private var stop = -1
  private var started = 0.0
  private var runtime = 0.0
  private var landing: Pose = (0, 9, 0, 0.89, 115)
  private var finale: Leg?
  private var landed: CameraPose?
  private var drag = (x: 0.0, z: 0.0)
  private var lensFrom = 48.0
  private var flinch = (yaw: 0.0, pitch: 0.0, vy: 0.0, vp: 0.0)
  private var felt = -Double.infinity
  private var draw = (x: 0.0, z: 0.0, until: -Double.infinity)
  private var season = 0
  private var run = 0.0
  private var dark = 0
  private var views = [(eye: SIMD3<Double>, look: SIMD3<Double>)]()
  private var stooped = -Double.infinity
  private var burst = -Double.infinity
  private(set) var why = ""
  private var lit: (x: Double, z: Double)?
  private var back = (value: 0.0, speed: 0.0)
  private var steady = -1
  private var stood = 0.0
  private var stake = 0.55
  static let deciding: Set<String> = ["melee", "contact", "breach", "gate", "gatefall", "storm", "foothold", "ladder", "rout", "duel", "capture", "stand", "hero", "boulder"]
  private var roll = 1.0
  private var loft = 0.0
  private var loftFrom = 0.0
  private var eased = 0.0
  private var high = (value: 0.0, speed: 0.0)
  private var given: CameraPose?
  private var rising = (time: -Double.infinity, cut: 0, eye: SIMD3<Double>.zero, up: 0.0, speed: 0.0)

  private var ending = (time: -Double.infinity, cut: -1, eye: SIMD3<Double>.zero)

  init() {}

  func reset() {
    ending.cut = -1
    token = .min
    visited.removeAll()
    last = -.infinity
    tempo = 1
    cues.removeAll()
    touched = -.infinity
    from = nil
    take = nil
    history.removeAll()
    views.removeAll()
    stooped = -.infinity
    burst = -.infinity
    steady = -1
    back = (0, 0)
    stake = 0.55
    slowed = -.infinity
    slowAt = -.infinity
    returning = false
    mode = .watch
    settled = false
    crowd.removeAll()
    marks.removeAll()
    leg = nil
    finale = nil
    stop = -1
  }

  func council(_ targets: [Mark], from pose: CameraPose, time: Double) {
    stage(.council, targets, pose, time)
  }

  func approach(_ targets: [Mark], from pose: CameraPose, into finish: CameraPose, length: Double, time: Double) {
    stage(.approach, targets.sorted { $0.at < $1.at }, pose, time)
    landing = (finish.x, finish.z, finish.angle, finish.pitch, finish.distance)
    landed = finish
    runtime = max(12, length)
  }

  func watch(from pose: CameraPose, time: Double) {
    stage(.watch, [], pose, time)
    returning = true
  }

  func move(_ kind: String, x: Double, z: Double) {
    guard x.isFinite, z.isFinite else { return }
    for i in marks.indices where marks[i].kind == kind {
      marks[i].x = x
      marks[i].z = z
    }
  }

  func skip(time: Double) {
    guard mode == .approach, finale == nil, !settled else { return }
    runtime = min(runtime, max(0, time - started) + 8)
  }

  private func stage(_ next: Mode, _ targets: [Mark], _ pose: CameraPose, _ time: Double) {
    mode = next
    marks = targets.filter { $0.x.isFinite && $0.z.isFinite && $0.at.isFinite }
    accept(pose)
    given = nil
    started = time
    settled = false
    touched = -.infinity
    take = nil
    from = nil
    leg = nil
    finale = nil
    stop = -1
    tempo = 1
    flinch = (0, 0, 0, 0)
    lift = (0, 0)
    history.removeAll()
    returning = false
  }

  func note(_ kind: String, x: Double, z: Double, weight: Double, time: Double) {
    guard x.isFinite, z.isFinite, weight.isFinite, time.isFinite, weight > 0 else { return }
    let spot = clear(x, z)
    cues.append(Cue(kind: kind, x: spot.x, z: spot.z, weight: min(1.2, weight), time: time))
    if cues.count > 40 { cues.removeFirst(cues.count - 40) }
  }

  private func accept(_ pose: CameraPose) {
    held = (pose.x, pose.z, pose.angle, pose.pitch, pose.distance)
    loft = pose.rise - base(held)
  }

  private func base(_ p: Pose) -> Double { level(p.x, p.z) + Director.height(p.distance) }

  func camera(_ p: Pose, loft: Double = 0) -> CameraPose {
    CameraPose(x: p.x, z: p.z, rise: base(p) + loft, angle: p.angle, pitch: p.pitch, distance: p.distance)
  }

  func takeOver(_ pose: CameraPose, time: Double) {
    ending.cut = -1
    steady = -1
    touched = time
    lift = (0, 0)
    accept(pose)
    given = pose
    take = nil
    from = nil
    leg = nil
    finale = nil
    tempo = 1
    slowAt = -.infinity
    returning = true
  }

  func manual(at time: Double) -> Bool { time - touched < Director.idle }

  func shot(_ stage: Stage, time: Double) -> CameraPose { shot(scene(stage), time: time) }

  private func scene(_ s: Stage) -> Scene {
    var bodies = [Body]()
    for f in s.figures where f.shown {
      var b = Body(id: f.id, attacker: f.attacker, x: f.x, z: f.z, hp: f.hp, kind: f.kind, target: f.target, reload: 0)
      b.wall = f.onWall
      b.up = f.onWall == nil ? 0 : max(0, f.y - level(f.x, f.z))
      b.routed = f.routed
      bodies.append(b)
    }
    var openings = [Opening]()
    for g in Site.gates where s.gates.indices.contains(g.id) {
      openings.append(Opening(key: "gate\(g.id)", x: g.at.x, z: g.at.z, width: g.width, health: g.kind == .ramp ? 0 : s.gates[g.id], ramp: g.kind == .ramp))
    }
    for k in Siege.sections where s.sections.indices.contains(k.id) {
      openings.append(Opening(key: "breach\(k.id)", x: k.at.x, z: k.at.z, width: 8, health: s.sections[k.id], breach: true))
    }
    var out = Scene(token: s.playerAttacks ? 1 : 2, clock: s.time, bodies: bodies, openings: openings)
    out.winner = s.winner
    out.tales = tales(s, out)
    let hosts = bodies.filter { $0.attacker }.count
    out.last = (hosts <= 2, bodies.count - hosts <= 2)
    return out
  }

  private func tales(_ s: Stage, _ b: Scene) -> [Moment] {
    var list = [Moment]()
    let pace = max(0.2, rate)
    for shell in s.shells {
      let eta = (shell.lands - s.time) / pace
      guard eta > -1, eta < 8 else { continue }
      let mark = b.openings.first { $0.breach && $0.health > 0 && hypot($0.x - shell.x, $0.z - shell.z) < 6 }
      let grave = mark.map { $0.health < 0.3 } ?? false
      let spot = clear(shell.x, shell.z)
      list.append(Moment(kind: grave ? "breach" : "boulder", key: mark?.key ?? "shell\(Int(shell.x / 8))\(Int(shell.z / 8))", x: spot.x, z: spot.z, eta: eta, weight: grave ? 1.05 : mark == nil ? 0.5 : 0.64))
    }
    for l in s.ladders where l.health > 0 {
      let fight = b.bodies.first { $0.attacker && $0.wall == l.wall && hypot($0.x - l.at.x, $0.z - l.at.z) < 14 }
      let up = Stage.deck(l.wall, l.at.x, l.at.z) - level(l.at.x, l.at.z)
      if let fight {
        list.append(Moment(kind: "foothold", key: "ladder\(l.id)", x: fight.x, z: fight.z, eta: 0, weight: 0.86, cast: [fight.id], up: up))
      } else if l.raised > 0.05 {
        list.append(Moment(kind: "ladder", key: "ladder\(l.id)", x: l.at.x, z: l.at.z, eta: 0, weight: l.up ? 0.5 : 0.7, up: up * 0.5))
      }
    }
    for p in s.places where p.fire > 0.15 && p.standing > 0.05 && Site.buildings.indices.contains(p.id) {
      let o = Site.buildings[p.id], turn = facing(o.at.x, o.at.z), out = hypot(o.width, o.depth) / 2 + 1
      list.append(Moment(kind: "blaze", key: "blaze\(p.id)", x: o.at.x + sin(turn) * out, z: o.at.z + cos(turn) * out, eta: 0, weight: 0.44 + 0.2 * p.fire))
    }
    for f in s.figures where f.shown && f.routed && f.speed > 0.4 {
      list.append(Moment(kind: "rout", key: "rout\(f.id)", x: f.x, z: f.z, eta: 0, weight: 0.55, cast: [f.id]))
    }
    if let f = s.figures.first(where: { $0.shown && $0.attacker && Site.zones[17].radius > hypot($0.x - Site.zones[17].at.x, $0.z - Site.zones[17].at.z) }) {
      list.append(Moment(kind: "keep", key: "keep", x: f.x, z: f.z, eta: 0, weight: 0.95, cast: [f.id]))
    }
    var still: (gap: Double, guardian: Body)?
    for d in b.bodies where !d.attacker && d.target == nil && (d.wall != nil || Director.edge(d.x, d.z).gap < 14) {
      for a in b.bodies where a.attacker && !a.routed {
        let gap = hypot(a.x - d.x, a.z - d.z)
        if gap > 16, gap < 75, gap < still?.gap ?? 1e9 { still = (gap, d) }
      }
    }
    if let still {
      let d = still.guardian
      let coming = b.bodies.contains { a in
        guard a.attacker, !a.routed, let t = tracks[a.id] else { return false }
        let gap = hypot(a.x - d.x, a.z - d.z)
        return gap < 60 && t.vx * (d.x - a.x) + t.vz * (d.z - a.z) > 0.3 * max(1, gap)
      }
      list.append(Moment(kind: "hush", key: "hush\(flank(d.x, d.z).rawValue)", x: d.x, z: d.z, eta: 0, weight: coming ? 0.66 : 0.36, cast: [d.id], up: d.up))
    }
    for d in b.bodies {
      guard !d.attacker, let id = d.wall else { continue }
      let w = Site.walls[id], turn = facing(d.x, d.z), out = SIMD2(sin(turn), cos(turn))
      var foe: (gap: Double, body: Body)?
      for a in b.bodies where a.attacker && a.wall == nil && !a.routed && !Director.within(a.x, a.z) {
        let dx = a.x - d.x, dz = a.z - d.z, gap = hypot(dx, dz)
        if gap > 24, gap < 75, (dx * out.x + dz * out.y) / gap > 0.7, gap < foe?.gap ?? 1e9 { foe = (gap, a) }
      }
      guard let foe else { continue }
      let moving = tracks[foe.body.id].map { hypot($0.vx, $0.vz) > 0.4 } ?? false
      let x = d.x - out.x * 1.6 + out.y * 4, z = d.z - out.y * 1.6 - out.x * 4
      let post = SIMD3(x, Stage.deck(id, x, z) + 2.9, z)
      list.append(Moment(post: post, kind: "walls", key: "walk\(w.id)", x: foe.body.x, z: foe.body.z, eta: 0, weight: moving ? 0.68 : 0.5, cast: [foe.body.id]))
    }
    return list
  }

  func shot(_ battle: Scene, time: Double) -> CameraPose {
    let p = drive(battle, time)
    if settled, let landed, mode == .approach, !manual(at: time) { return landed }
    if manual(at: time), let given { return given }
    given = nil
    var c = camera(p, loft: loft)
    let e = c.eye
    c.rise += max(0, ground(e.x, e.z) + 1.7 - e.y)
    c.rise += hover(c.eye, battle, time)
    c.rise += hold(c.eye, time)
    return c
  }

  private func hold(_ e: SIMD3<Double>, _ time: Double) -> Double {
    let gap = time - ending.time, same = mode == .watch && ending.cut == cuts && gap >= 0 && gap <= 0.5
    var up = 0.0
    if same {
      let most = 5.8 * min(0.1, gap), flat = hypot(e.x - ending.eye.x, e.z - ending.eye.z)
      let room = max(0, most * most - flat * flat).squareRoot(), climb = e.y - ending.eye.y
      up = min(room, max(-room, climb)) - climb
    }
    ending = (time, mode == .watch ? cuts : -1, e + SIMD3(0, up, 0))
    return up
  }

  private func hover(_ e: SIMD3<Double>, _ b: Scene, _ time: Double) -> Double {
    let gap = time - rising.time, step = min(0.1, max(0, gap))
    if gap > 0.5 || gap < 0 || rising.cut != cuts {
      rising = (time, cuts, e, 0, 0)
      return 0
    }
    guard step > 0 else { return rising.up }
    let v = (e - rising.eye) / step
    var want = 0.0
    if (v * v).sum() < 1600 {
      for s in [0.0, 0.35, 0.7, 1.1, 1.6, 2.1] {
        let p = e + v * s
        while want < 9, solid(p.x, p.y + want, p.z, 0.9, b) { want += 0.3 }
      }
    }
    rising.speed = min(2.8, max(-2.8, rising.speed + ((want - rising.up) * 12 - 7 * rising.speed) * step))
    rising.up = max(0, rising.up + rising.speed * step)
    rising.eye = e
    rising.time = time
    return rising.up
  }

  private func drive(_ battle: Scene, _ time: Double) -> Pose {
    guard time.isFinite else { return held }
    if token != battle.token || battle.clock + 0.5 < sim { begin(battle, time) }
    let dt = min(0.1, max(0, time - last))
    let gap = time - last
    last = max(last, time)
    observe(battle, time, gap)
    if manual(at: time) {
      tempo = 1
      if mode == .approach && time - started >= runtime { settled = true }
      lens += (48 - lens) * min(1, dt * 4)
      relax(dt)
      return held
    }
    if mode == .council {
      lens += (48 - lens) * min(1, dt * 2)
      relax(dt)
      return survey(battle, time)
    }
    if mode == .approach { return advance(battle, time, dt) }
    if let t = take {
      let age = time - t.began
      if age >= Director.shortest, time - considered > 0.25 {
        considered = time
        let found = moments(battle, time)
        let here = found.first { $0.key == t.moment.key }
        if t.post == nil, t.scale != .wide, !watched(held, battle) {
          dark += 1
        } else {
          dark = 0
          lit = (aim.x, aim.z)
        }
        var due = false
        let empty = here == nil && !["opening", "end"].contains(t.moment.kind)
        if let grave = found.first(where: { decisive($0) && $0.key != t.moment.key && hypot($0.x - held.x, $0.z - held.z) > 18 }), time - burst > 180, !decisive(t.moment) || age > 12 {
          due = true
          burst = time
          why = grave.kind
        }
        if battle.winner != nil {
          due = t.moment.kind != "end"
          why = "end"
        } else if dark >= 10 {
          due = true
          why = "blocked"
        } else if t.post != nil, held.distance > t.pose.distance * 2.8 {
          due = true
          why = "gone"
        } else if empty, age > 7.5, !inherit(found) {
          due = due || deserted(battle)
          why = due ? "deserted" : why
        }
        if !due, t.post == nil, !Director.deciding.contains(t.moment.kind), clearance(eye(held, loft), battle) < 9 {
          due = true
          why = "crowded"
        }
        if !due, age >= Director.patience {
          why = "time"
          due = age >= t.length
          if let here, here.eta > 0.2, here.eta < Director.longest - 3 - age { due = false }
          let now = here.map { worth($0) } ?? 0
          if let rival = found.filter({ $0.key != t.moment.key }).max(by: { worth($0) < worth($1) }),
            rival.weight > 0.8, rival.eta > 0.6, rival.eta < 4.5, worth(rival) > now + (rival.weight > 0.95 ? 0.15 : 0.35) { due = true }
          if ["gate", "gatefall", "breach", "storm"].contains(t.moment.kind), !met.keys.contains(where: { $0.hasPrefix("fight") }),
            battle.openings.contains(where: { $0.health <= 0 && hypot($0.x - t.moment.x, $0.z - t.moment.z) < 12 }) { due = false }
        }
        if due || (age >= Director.longest - 0.3 && battle.winner == nil) { cast(battle, time, found) }
      }
    } else {
      cast(battle, time, moments(battle, time))
    }
    stake += ((Director.deciding.contains(kind) ? 1 : 0) - stake) * (1 - exp(-dt / 240))
    pace(battle, time)
    let before = (pose: held, loft: stood)
    var wanted = compose(battle, time, dt)
    if steady == cuts, take?.post == nil, dt > 0 {
      let a = eye(before.pose, before.loft), c = eye(wanted, loft)
      let far = hypot(hypot(c.x - a.x, c.z - a.z), c.y - a.y), most = 5.1 * dt
      if far > most {
        let share = most / far
        wanted = mix(before.pose, wanted, share)
        loft = before.loft + (loft - before.loft) * share
      }
    }
    steady = cuts
    stood = loft
    held = wanted
    return wanted
  }

  private func decisive(_ m: Moment) -> Bool {
    ["hero", "gatefall"].contains(m.kind) || (m.kind == "breach" && m.weight > 0.9 && m.eta < 4.5) || (m.kind == "gate" && m.eta < 6)
  }

  private func inherit(_ found: [Moment]) -> Bool {
    guard var t = take, t.post == nil else { return false }
    let near = found.filter { $0.post == nil && $0.size == 0 && abs($0.up - t.moment.up) < 1.5 && !$0.cast.isEmpty && hypot($0.x - aim.x, $0.z - aim.z) < 20 }
    guard let next = near.max(by: { worth($0) < worth($1) }) else { return false }
    t.moment.key = next.key
    t.moment.cast = next.cast
    take = t
    return true
  }

  private func deserted(_ b: Scene) -> Bool {
    let reach = max(16, held.distance * 0.6)
    return !b.bodies.contains { $0.hp > 0 && hypot($0.x - held.x, $0.z - held.z) < reach }
  }

  private func survey(_ b: Scene, _ time: Double) -> Pose {
    guard !marks.isEmpty else { return held }
    if leg == nil || time >= leg!.began + leg!.travel + leg!.linger {
      stop = (stop + 1) % marks.count
      let m = marks[stop]
      kind = m.kind
      scale = .wide
      let taste = [0.4, 1.0, 0.65, 1.35, 0.5, 1.15][stop % 6]
      var best: (score: Double, leg: Leg)?
      for distance in [34.0, 44, 58] {
        for pitch in [0.3, 0.42, 0.62] {
          for i in 0..<7 {
            let angle = 0.3 + 0.22 * Double(i)
            let pose: Pose = (m.x, m.z, angle + facing(m.x, m.z), pitch, distance)
            let drift = i % 2 == 0 ? 0.007 : -0.007
            guard !blocked(pose, b), !blocked((pose.x, pose.z, pose.angle + drift * 9, pitch, distance), b), sees(pose, b) else { continue }
            var score = -abs(angle - taste) * 0.7 - abs(pitch - 0.34 - 0.08 * Double(stop % 2)) - abs(distance - (stop % 3 == 1 ? 34 : 46)) * 0.01
            if score < (best?.score ?? -99) - 0.01 { continue }
            let route = travel(to: pose, b, time: time, slow: 1.7, least: 6)
            score -= route.trouble * 0.5 + route.leg.bump * 0.4
            if score > (best?.score ?? -99) {
              var l = route.leg
              l.drift = drift
              l.linger = 5
              best = (score, l)
            }
          }
        }
      }
      if var next = best?.leg {
        next.linger = marks.count == 1 ? 40 : 5
        leg = next
      } else {
        var next = travel(to: (m.x * 0.5, 9, 0.35, 0.6, 92), b, time: time, slow: 1.7, least: 6).leg
        next.linger = 5
        next.drift = 0.006
        leg = next
      }
      glides += 1
    }
    loft *= exp(-min(0.1, max(0, time - eased)) * 1.2)
    eased = time
    held = ride(leg!, time)
    return held
  }

  private func advance(_ b: Scene, _ time: Double, _ dt: Double) -> Pose {
    if settled { return held }
    let left = runtime - (time - started)
    if let f = finale {
      let u = ease((time - f.began) / f.travel)
      if let landed { loft += ((landed.rise - base(landing)) - loft) * u * u }
      lens = lensFrom * pow(48 / lensFrom, u)
      relax(dt)
      held = ride(f, time)
      if time >= f.began + f.travel {
        held = landing
        loft = landed.map { $0.rise - base(landing) } ?? 0
        lens = 48
        sway = (0, 0, 0)
        settled = true
      }
      return held
    }
    if left <= 12.5 || marks.isEmpty {
      let route = travel(to: landing, b, time: time, slow: 1.15, least: 5.5)
      if left <= max(5.5, min(12, route.leg.travel)) || marks.isEmpty {
        var f = route.leg
        f.travel = max(4.5, min(12, max(left, min(route.leg.travel, 8))))
        finale = f
        lensFrom = lens
        glides += 1
        kind = "handover"
        scale = .wide
        return held
      }
    }
    let age = time - started
    let due = marks.lastIndex { $0.at <= age } ?? 0
    let old = take.map { time - $0.began } ?? 99
    if take == nil || (old >= Director.shortest && ((due != stop && left > 14) || (old >= 11.6 && left > 18))) {
      stop = due
      let m = marks[due]
      cast(b, time, [Moment(kind: m.kind, key: "\(m.kind)\(due)", x: clear(m.x, m.z).x, z: clear(m.x, m.z).z, eta: 0, weight: m.weight)], staged: true)
    }
    if let t = take, stop >= 0, t.moment.kind == marks[stop].kind, t.scale != .wide, clear(marks[stop].x, marks[stop].z) == (marks[stop].x, marks[stop].z) {
      let reach = hypot(marks[stop].x - t.moment.x, marks[stop].z - t.moment.z)
      let share = min(1, 13 / max(0.001, reach))
      drag = ((marks[stop].x - t.moment.x) * share, (marks[stop].z - t.moment.z) * share)
    } else {
      drag = (0, 0)
    }
    held = compose(b, time, dt)
    return held
  }

  private func sees(_ p: Pose, _ b: Scene) -> Bool {
    let e = eye(p)
    let steps = max(14, Int(p.distance))
    let near = clear(p.x, p.z) != (p.x, p.z)
    let ty = level(p.x, p.z) + (near ? 11.5 : 1.4)
    for k in 1..<steps {
      let f = Double(k) / Double(steps)
      if solid(e.x + (p.x - e.x) * f, e.y + (ty - e.y) * f, e.z + (p.z - e.z) * f, 0, b, sight: true) { return f > 0.93 }
    }
    return true
  }

  private func watched(_ p: Pose, _ b: Scene) -> Bool {
    let e = eye(p, loft), floor = ground(p.x, p.z), top = max(base(p) + loft, floor + 1.2)
    if solid(p.x, top, p.z, 0, b, sight: true) { return sees(p, b) }
    let steps = max(20, Int(p.distance / 0.9))
    for k in 1..<steps {
      let f = Double(k) / Double(steps) * 0.96
      if solid(e.x + (p.x - e.x) * f, e.y + (top - e.y) * f, e.z + (p.z - e.z) * f, 0, b, sight: true) { return false }
    }
    return true
  }

  private func travel(to goal: Pose, _ b: Scene, time: Double, slow: Double, least: Double) -> (leg: Leg, trouble: Double) {
    let length = max(least, glideTime(held, goal) * slow)
    var best: (leg: Leg, trouble: Double)?
    for bump in [0.0, 0.18, 0.36, 0.56] {
      for early in [false, true] {
        let l = Leg(from: held, to: goal, began: time, travel: length, linger: 0, bump: bump, early: early, drift: 0)
        let start = eye(held)
        var hits = 0.0
        for i in 1...30 {
          let p = path(l, Double(i) / 30), e = eye(p)
          if hypot(e.x - start.x, e.z - start.z) < 2 { continue }
          if blocked(p, b) { hits += 1 }
        }
        if best == nil || hits < best!.trouble { best = (l, hits) }
        if hits == 0 { return best! }
      }
    }
    return best!
  }

  private func path(_ l: Leg, _ u: Double) -> Pose {
    let t = ease(u)
    let rise = l.early ? ease(u * 1.55) : t, shift = l.early ? ease((u - 0.12) / 0.88) : t
    var p = mix(l.from, l.to, shift)
    p.pitch = l.from.pitch + (l.to.pitch - l.from.pitch) * rise
    p.distance = l.from.distance * pow(l.to.distance / l.from.distance, rise)
    let hump = sin(.pi * min(1, max(0, t)))
    p.pitch = min(1.4, p.pitch + l.bump * hump * hump)
    return p
  }

  private func ride(_ l: Leg, _ time: Double) -> Pose {
    let age = time - l.began
    var p = path(l, age / l.travel)
    let rest = max(0, age - l.travel * 0.7)
    let creep = rest * rest / (rest + 3)
    p.angle += l.drift * creep
    return p
  }

  private func bodies(_ b: Scene) -> [(id: Int, x: Double, z: Double)] {
    if mode != .watch && !crowd.isEmpty { return crowd.map { (-1, $0.x, $0.z) } }
    return b.bodies.compactMap { $0.hp > 0 && $0.y < 6 ? ($0.id, $0.x, $0.z) : nil }
  }

  private func begin(_ b: Scene, _ time: Double) {
    token = b.token
    season += 1
    sim = b.clock
    sampled = sim
    tracks.removeAll()
    gates = b.openings.map(\.health)
    wear = b.openings.map { _ in 0 }
    blows.removeAll()
    struck.removeAll()
    visited.removeAll()
    met.removeAll()
    capture = b.capture
    swing = 0
    take = nil
    from = nil
    history.removeAll()
    last = time
    slowed = time - 45
    slowAt = -.infinity
    rate = 1
    lift = (0, 0)
    cues.removeAll { $0.time < time - 6 }
  }

  private func observe(_ b: Scene, _ time: Double, _ gap: Double) {
    let now = b.clock
    if now > sim, gap > 0.0001 { rate += (min(4, max(0.1, (now - sim) / gap)) - rate) * min(1, gap * 4) }
    sim = now
    cues.removeAll { time - $0.time > 7 }
    let step = now - sampled
    guard step >= 0.1 || tracks.isEmpty else { return }
    sampled = now
    let ease = min(1, step * 2.5)
    for u in b.bodies {
      guard u.hp > 0 else {
        tracks[u.id] = nil
        continue
      }
      guard var t = tracks[u.id], step > 0, hypot(u.x - t.x, u.z - t.z) < 8 else {
        tracks[u.id] = Track(x: u.x, z: u.z, y: u.y)
        continue
      }
      t.vy += ((u.y - t.y) / step - t.vy) * ease
      t.y = u.y
      t.vx += ((u.x - t.x) / step - t.vx) * ease
      t.vz += ((u.z - t.z) / step - t.vz) * ease
      t.x = u.x
      t.z = u.z
      tracks[u.id] = t
    }
    guard step > 0 else { return }
    if gates.count != b.openings.count {
      gates = b.openings.map(\.health)
      wear = gates.map { _ in 0 }
    }
    for (i, o) in b.openings.enumerated() {
      let fall = max(0, gates[i] - o.health) / step
      wear[i] += (min(0.12, fall) - wear[i]) * min(1, step * 0.8)
      if gates[i] > 0, o.health <= 0 { note(o.breach ? "breach" : "gatefall", x: o.x, z: o.z, weight: o.breach ? 1.05 : 1, time: time) }
      if gates[i] - o.health > 0.02 {
        blows[i] = gates[i] - o.health
        struck[i] = sim
      }
      gates[i] = o.health
    }
    let turn = (b.capture - capture) / step
    if abs(turn) > 0.002, turn * swing < 0, b.capture > 0.12 { note("capture", x: b.prize.x, z: b.prize.z, weight: 0.9, time: time + 1) }
    if abs(turn) > 0.002 { swing = turn }
    capture = b.capture
  }

  private func region(_ x: Double, _ z: Double) -> Int {
    let within = Director.within(x, z)
    var best = (gap: 1e9, id: 0)
    for zone in Site.zones where zone.inside == within {
      let gap = hypot(x - zone.at.x, z - zone.at.z) - zone.radius
      if gap < best.gap { best = (gap, zone.id) }
    }
    return best.id
  }

  func moments(_ b: Scene, _ time: Double) -> [Moment] {
    if let winner = b.winner { return [Moment(kind: "end", key: "end", x: winner ? b.prize.x : 0, z: winner ? b.prize.z + 5 : 6, eta: 0, weight: 1)] }
    var list = [Moment]()
    let alive = b.bodies.filter { $0.hp > 0 && !$0.tail && $0.y < 6 && $0.tale == nil }
    let hosts = alive.filter { $0.attacker }, guards = alive.filter { !$0.attacker }
    let pace = max(0.2, rate)
    var fighting: [(a: Body, d: Body)] = []
    for a in hosts {
      for d in guards {
        let dx = abs(a.x - d.x), dz = abs(a.z - d.z)
        guard dx < 32, dz < 32, a.wall != nil && a.wall == d.wall || !parted(a.x, a.z, d.x, d.z, b) else { continue }
        if dx <= 7.4 && dz <= 6.4 {
          fighting.append((a, d))
          continue
        }
        guard hypot(dx, dz) < 32, let p = tracks[a.id], let q = tracks[d.id] else { continue }
        let nx = (d.x - a.x) / hypot(dx, dz), nz = (d.z - a.z) / hypot(dx, dz)
        let closing = (p.vx - q.vx) * nx + (p.vz - q.vz) * nz
        guard closing > 0.4 else { continue }
        let eta = max(0, hypot(dx, dz) - 6.9) / closing / pace
        guard eta < 9 else { continue }
        let place = region(d.x, d.z)
        let fresh = met["fight\(place)"] == nil
        list.append(Moment(kind: "contact", key: "fight\(place)", x: (a.x + d.x) / 2, z: (a.z + d.z) / 2, eta: eta, weight: met.isEmpty ? 1 : fresh ? 0.92 : 0.5, cast: [a.id, d.id]))
      }
    }
    for (a, d) in fighting {
      let place = region(a.x, a.z), name = "fight\(place)"
      let since = met[name] ?? time
      met[name] = since
      let x = (a.x + d.x) / 2, z = (a.z + d.z) / 2
      var near = 0
      for f in fighting {
        let fx: Double = (f.a.x + f.d.x) / 2 - x
        let fz: Double = (f.a.z + f.d.z) / 2 - z
        if hypot(fx, fz) < 15 { near += 1 }
      }
      let fresh = time - since < 5
      let drama = 1 - min(a.hp, d.hp)
      let worn = a.kind != 1 && d.kind != 1 && max(a.hp, d.hp) < 0.45
      let label = fresh ? "contact" : worn ? "duel" : "melee"
      let key = worn && !fresh ? "duel\(a.id)-\(d.id)" : name
      let heat: Double = 0.4 + 0.06 * Double(near) + 0.16 * drama + (worn ? 0.12 : 0)
      list.append(Moment(kind: label, key: key, x: x, z: z, eta: fresh ? since - time : 0, weight: fresh ? 0.9 : min(0.78, heat), cast: [a.id, d.id], up: max(a.up, d.up)))
    }
    for (i, o) in b.openings.enumerated() where !o.ramp {
      let turn = facing(o.x, o.z), ox = sin(turn), oz = cos(turn)
      if o.health > 0 {
        if o.breach {
          guard o.health < 0.6, let hit = struck[i], sim - hit < 150 else { continue }
          let next = o.health <= (blows[i] ?? 0) * 1.35
          list.append(Moment(kind: "breach", key: o.key, x: o.x + ox * 5.5, z: o.z + oz * 5.5, eta: next ? 3 : 14, weight: next ? 0.96 : 0.5))
          continue
        }
        guard !o.breach, wear.indices.contains(i), wear[i] > 0.002 else { continue }
        let eta = o.health / wear[i] / pace
        let ram = hosts.first { hypot($0.x - o.x, $0.z - o.z) < 10 }
        list.append(Moment(kind: "gate", key: o.key, x: o.x + ox * 5.5, z: o.z + oz * 5.5, eta: min(eta, 30), weight: eta < 11 ? 0.98 : 0.56, cast: ram.map { [$0.id] } ?? []))
        continue
      }
      for a in hosts {
        let along = (a.x - o.x) * ox + (a.z - o.z) * oz, across = abs((a.x - o.x) * oz - (a.z - o.z) * ox)
        guard across < 5, abs(along) < 14, let t = tracks[a.id] else { continue }
        if along < -4 {
          met["storm\(o.key)"] = time
          continue
        }
        let inward = -(t.vx * ox + t.vz * oz)
        guard along > 3.2, along < 11, across < 3.5, inward > 0.5 else { continue }
        let x = o.x - ox * 7, z = o.z - oz * 7
        if met.isEmpty {
          list.append(Moment(kind: "contact", key: "fight\(region(x, z))", x: x, z: z, eta: (along + 3.8) / inward / pace, weight: 1))
        } else {
          list.append(Moment(kind: "storm", key: "storm\(o.key)", x: x, z: z, eta: (along + 5) / inward / pace, weight: met["storm\(o.key)"] == nil ? 0.9 : 0.52))
        }
      }
    }
    for a in b.arrivals {
      let eta = (a.at - sim) / pace
      guard eta > -4, eta < 8 else { continue }
      list.append(Moment(kind: "wave", key: a.key, x: a.x, z: a.z, eta: eta, weight: 0.72, cast: a.cast.map { [$0] } ?? []))
    }
    for u in alive where u.kind == 1 {
      guard let id = u.target, let v = b.body(id), v.hp > 0, hypot(u.x - v.x, u.z - v.z) > 9 else { continue }
      list.append(Moment(kind: "volley", key: "volley\(u.id)", x: u.x + (v.x - u.x) * 0.22, z: u.z + (v.z - u.z) * 0.22, eta: 0, weight: 0.46, cast: [u.id], up: u.up))
    }
    for team in [true, false] {
      let left = team ? hosts : guards
      guard team ? b.last.host : b.last.guard, !left.isEmpty, left.count <= 2, left.reduce(0, { $0 + $1.hp }) < 1.3 else { continue }
      let u = left.max { $0.hp < $1.hp }!
      list.append(Moment(kind: "stand", key: "stand\(team)", x: u.x, z: u.z, eta: 0, weight: 1, cast: [u.id]))
    }
    if b.capture > 0.05 {
      list.append(Moment(kind: "capture", key: "capture", x: b.prize.x, z: b.prize.z, eta: 0, weight: 0.5 + 0.45 * b.capture))
    }
    list += b.tales
    var led = [Site.Side: (gap: Double, body: Body)]()
    var high: (rise: Double, body: Body)?
    for u in hosts where !Director.within(u.x, u.z) && u.wall == nil && !u.routed {
      let side = flank(u.x, u.z), gap = Director.edge(u.x, u.z).gap
      if gap < led[side]?.gap ?? 1e9 { led[side] = (gap, u) }
      let rise = level(u.x, u.z)
      if rise > 26, rise > high?.rise ?? 0 { high = (rise, u) }
    }
    for (side, lead) in led.sorted(by: { $0.key.rawValue < $1.key.rawValue }) where side != .south || fighting.isEmpty {
      let u = lead.body, moving = tracks[u.id].map { hypot($0.vx, $0.vz) > 0.3 } ?? false
      list.append(Moment(kind: "march", key: "march\(side.rawValue)", x: u.x, z: u.z, eta: 0, weight: moving ? (side == .south ? 0.46 : 0.6) : 0.22, cast: [u.id]))
    }
    if let u = high?.body { list.append(Moment(kind: "ridge", key: "ridge\(region(u.x, u.z))", x: u.x, z: u.z, eta: 0, weight: 0.68, cast: [u.id])) }
    for d in guards where !Director.within(d.x, d.z) {
      list.append(Moment(kind: "sortie", key: "sortie\(region(d.x, d.z))", x: d.x, z: d.z, eta: 0, weight: 0.46, cast: [d.id]))
    }
    if fighting.isEmpty, let u = led[.south]?.body ?? hosts.first,
      let d = guards.min(by: { hypot($0.x - u.x, $0.z - u.z) < hypot($1.x - u.x, $1.z - u.z) }) {
      list.append(Moment(kind: "watch", key: "watch\(region(d.x, d.z))", x: d.x, z: d.z, eta: 0, weight: 0.4, cast: [d.id]))
    }
    for u in b.bodies where u.hp > 0 {
      guard let tale = u.tale else { continue }
      let first = met["seen\(u.id)"] ?? time
      met["seen\(u.id)"] = first
      let worth = ["dragon": 0.8, "warden": 0.78, "herald": 0.64, "eagle": 0.52, "troll": 0.5][tale] ?? 0.5
      list.append(Moment(kind: tale, key: "\(tale)\(u.id)", x: u.x, z: u.z, eta: 0, weight: worth + (time - first < 8 ? 0.2 : 0) + (u.target != nil ? 0.14 : 0), cast: [u.id], y: u.y, size: u.size))
    }
    for c in cues { list.append(Moment(kind: c.kind, key: "\(c.kind)\(Int(c.x / 6))\(Int(c.z / 6))", x: c.x, z: c.z, eta: c.time - time, weight: c.weight)) }
    return list
  }

  private func worth(_ m: Moment) -> Double {
    let timing = m.eta > 9 ? 0.45 : m.eta > 5.5 ? 1 - (m.eta - 5.5) * 0.12 : m.eta >= -1 ? 1 : max(0.2, 1 + (m.eta + 1) * 0.26)
    var value = m.weight * timing
    if Director.deciding.contains(m.kind) { value += min(0.4, max(0, (0.62 - stake) * 1.6)) }
    let now = last
    let staying = m.weight < 0.3 ? 0 : history.last?.key == m.key ? history.suffix(3).filter { $0.key == m.key }.count : 0
    if staying == 1 && history.suffix(3).allSatisfy({ hypot($0.x - m.x, $0.z - m.z) < 26 }) == false || (staying == 2 && history.last!.scale != .close) { return value + 0.06 }
    for h in history.suffix(5) where h.key == m.key { value -= 0.2 * max(0, 1 - (now - h.time) / 45) }
    if m.kind == "march" && m.weight < 0.3 { return value }
    let near = history.reversed().prefix { hypot($0.x - m.x, $0.z - m.z) < 26 }.count
    if near >= 3, !(m.weight > 0.9 && m.eta > 0) { value -= 0.3 + 0.12 * Double(near - 3) }
    value += 0.16 * min(1, max(0, (now - (visited[flank(m.x, m.z)] ?? now - 60) - 25) / 50))
    return value
  }

  private static let favour: [String: [Double]] = [
    "opening": [1, 0, 0], "end": [1, 0.5, 0], "contact": [0.1, 0.26, 0.24], "melee": [0.08, 0.2, 0.26],
    "duel": [-0.4, 0.05, 0.36], "gate": [0, 0.3, 0.14], "gatefall": [0.02, 0.32, 0.1], "breach": [0.22, 0.34, -0.1],
    "storm": [-0.1, 0.3, 0.16], "wave": [0.34, 0.2, -0.1], "volley": [-0.1, 0.24, 0.24], "stand": [-0.1, 0.16, 0.3],
    "column": [0.16, 0.24, 0.1], "walls": [-0.1, 0.22, 0.26], "hush": [0.1, 0.1, 0.28], "hero": [-0.4, 0.1, 0.4], "horns": [0.1, 0.24, 0.1], "loose": [0, 0.3, 0.16],
    "capture": [0.12, 0.28, 0.04], "march": [0.3, 0.16, 0.2], "watch": [0, 0.2, 0.28], "dragon": [0.3, 0.26, 0.1], "herald": [0.24, 0.26, 0.14], "eagle": [0.2, 0.24, 0.2], "warden": [0.3, 0.26, 0.06], "troll": [0, 0.22, 0.26], "foothold": [0.02, 0.32, 0.2], "ladder": [0.06, 0.32, 0.14], "blaze": [0.22, 0.24, -0.1], "rout": [0.16, 0.26, 0.1], "keep": [0.02, 0.3, 0.2], "boulder": [0.1, 0.26, -0.1], "ridge": [0.36, 0.26, 0.08], "sortie": [0.1, 0.26, 0.2],
  ]

  private func chance(_ n: Int) -> Double {
    var v = UInt64(truncatingIfNeeded: n &* 7919 &+ serial &* 104729 &+ season &* 15485863 &+ 17) &* 0x9e37_79b9_7f4a_7c15
    v ^= v >> 31
    v = v &* 0xbf58_476d_1ce4_e5b9
    return Double((v ^ (v >> 29)) >> 11) / 9_007_199_254_740_992
  }

  private func cast(_ b: Scene, _ time: Double, _ found: [Moment], staged: Bool = false) {
    serial += 1
    var pool = found
    let sinceWide = time - (history.last { $0.scale == .wide }?.time ?? -100)
    if !staged && history.isEmpty && !returning && sim < 25 { pool = [Moment(kind: "opening", key: "opening", x: 0, z: 14, eta: 0, weight: 1)] }
    var ranked = [(Moment, Double)]()
    for m in pool.sorted(by: { worth($0) > worth($1) }) where !ranked.contains(where: { $0.0.key == m.key }) {
      ranked.append((m, worth(m)))
      if ranked.count == 4 { break }
    }
    let recent = views.suffix(10)
    if let other = pool.filter({ m in !ranked.contains { $0.0.key == m.key } && !recent.contains { hypot($0.look.x - m.x, $0.look.z - m.z) < 30 } }).max(by: { worth($0) < worth($1) }) {
      ranked.append((other, worth(other)))
    }
    let previous = take
    let hot = found.contains { ($0.kind == "contact" || $0.weight > 0.84) && $0.eta < 12 }
    let busy = found.contains { ["melee", "duel", "gate", "foothold", "storm"].contains($0.kind) }
    let calm = mode == .approach ? 0.95 : hot ? 1.0 : busy ? 1.25 : 1.7
    var best: (score: Double, take: Take)?
    var n = 0
    for (m, value) in ranked {
      let turn = facing(m.x, m.z), way = (x: sin(turn), z: cos(turn)), side = flank(m.x, m.z)
      if let e = m.post, let id = m.cast.first, let u = b.body(id) {
        n += 1
        let aim = SIMD3(u.x, level(u.x, u.z) + 1.2, u.z), v = e - aim, far = (v * v).sum().squareRoot()
        guard !solid(e.x, e.y, e.z, 1.2, b), open(e, aim + v * 0.03, b), !b.bodies.contains(where: { $0.hp > 0 && abs(level($0.x, $0.z) + $0.up - e.y) < 12 && hypot(max(0, abs($0.x - e.x) - 3.1), max(0, abs($0.z - e.z) - 2.6)) < Director.nearest }) else { continue }
        let pose: Pose = (aim.x, aim.z, atan2(v.x, v.z), asin(v.y / far), far)
        var t = Take(moment: m, scale: .wall, pose: pose, drift: 0, push: 0, began: time, length: 34, lead: 0)
        t.lens = far > 45 ? 32 : 40
        t.post = e
        t.loft = aim.y - base(pose)
        let again: Double = history.last?.scale == .wall ? 0.12 : 0
        let old: Double = stale(e, aim, m.weight)
        let score: Double = value + 0.42 - again - old + 0.1 * chance(n * 31)
        if score > (best?.score ?? -99) { best = (score, t) }
        continue
      }
      if m.size > 0 {
        for t in posts(m, b, time) {
          n += 1
          var worn = 0.0
          for h in history.suffix(8) where h.key == m.key { worn += (abs(wrap(t.0.pose.angle - h.angle)) < 0.6 ? 0.16 : 0) + (h.scale == t.0.scale ? 0.06 : 0) }
          let taste: Double = (Director.favour[m.kind] ?? [0, 0.2, 0.2])[t.0.scale.rawValue]
          let again: Double = history.last?.scale == t.0.scale ? 0.2 : 0
          let old: Double = stale(t.0.post ?? .zero, SIMD3(t.0.pose.x, 0, t.0.pose.z), m.weight)
          let score: Double = value - worn + taste + t.1 - again + 0.12 * chance(n * 31) - old
          if score > (best?.score ?? -99) { best = (score, t.0) }
        }
        continue
      }
      let heart = middle(m.x, m.z), foreign = previous.map { flank($0.moment.x, $0.moment.z) != side } ?? false
      for size in [Scale.wide, .wall, .close] {
        let liking = (Director.favour[m.kind] ?? [0, 0.24, 0.2])[size.rawValue]
        var base = value + liking
        if let h = history.last { base -= h.scale == size ? 0.24 : 0 }
        if let h = history.last, h.key == m.key { base += size.rawValue == h.scale.rawValue + 1 ? 0.3 : -0.25 }
        else if let h = history.last, h.scale == .close { base += size == .wide ? 0.16 : size == .close ? -0.1 : 0 }
        if history.count > 1, history[history.count - 2].scale == size { base -= 0.07 }
        if size == .wide { base += min(0.3, max(0, (sinceWide - 75) * 0.006)) - (sinceWide < 45 ? 0.3 : 0) }
        if foreign && side != .south { base += size == .wide ? 0.2 : size == .close ? -0.22 : 0.04 }
        let kit: [(distance: Double, lens: Double)] = size == .wide ? [(70, 48), (84, 40)] : size == .wall ? [(23, 44), (27, 30)] : [(9, Director.glass(9, 23)), (11, Director.glass(11, 24)), (13, Director.glass(13, 25))]
        for (frame, glass) in kit {
          let reach = Director.stretch(glass)
          let distance = frame * reach
          let low = frame == 9
          if low && m.up > 0.5 { continue }
          for tilt in low ? [0.115] : size == .wide ? [0.24, 0.36, 0.56] : size == .wall ? [0.13, 0.24, 0.42] : [0.085, 0.15, 0.3] {
            let pitch = tilt / pow(reach, 0.7)
            for i in 0..<11 {
              n += 1
              let angle = 0.22 + 0.27 * Double(i)
              let team = m.cast.first.flatMap { b.body($0)?.attacker } ?? !Director.within(m.x, m.z)
              let lead = size == .wide ? 0 : (m.cast.count == 1 ? (team ? -1.0 : 1.0) * frame * 0.1 : 0)
              let share = size == .wide ? 0.5 : 1.0
              let pose: Pose = (heart.x + (m.x - heart.x) * share + way.x * lead, heart.z + (m.z - heart.z) * share + way.z * lead, turn + angle, pitch, distance)
              let away = angle > 1.57 ? -1.0 : 1.0
              var candidate = Take(moment: m, scale: size, pose: pose, drift: away * (chance(n) > 0.4 ? 0.011 : -0.009), push: size == .wide ? 0.007 : 0.006, began: time, length: min(Director.longest - 1, (size == .wide ? 30 : size == .wall ? 28 : 25) * min(1.4, calm) + 5 * chance(n * 17)), lead: lead)
              candidate.lens = glass
              candidate.way = way
              candidate.loft = m.up
              candidate.low = low
              let stooping: Double = low ? 0.14 + min(0.6, max(0, time - stooped - 20) * 0.01) : 0
              if let best, base + stooping + (returning ? 1.3 : 0.62) < best.score { continue }
              guard var score = inspect(candidate, b) else { continue }
              let spot = eye(pose, m.up)
              let old: Double = stale(SIMD3(spot.x, spot.y, spot.z), SIMD3(pose.x, 0, pose.z), m.weight)
              score += stooping
              score -= old + bare(candidate, b)
              score += base - (tilt > 0.4 || (size == .close && tilt > 0.2) ? 0.12 : 0) + 0.1 * chance(n * 31) + (glass < 32 ? 0.08 : 0)
              if m.kind == "storm" { score += angle > 1.9 ? 0.2 : -0.15 }
              if ["wave", "march", "column", "horns", "gate", "gatefall", "breach", "opening"].contains(m.kind) && !Director.within(m.x, m.z) { score += angle > 0.4 && angle < 1.2 ? 0.12 : 0 }
              if m.kind == "watch" { score += angle > 1.7 && angle < 2.7 ? 0.1 : 0 }
              for h in history.suffix(8) where h.key == m.key && abs(wrap(pose.angle - h.angle)) < 0.6 { score -= 0.17 }
              if let p = previous, !returning {
                let turn = abs(wrap(pose.angle - held.angle)), shift = hypot(pose.x - held.x, pose.z - held.z)
                let ratio = abs(log(distance / held.distance))
                if turn < 0.55 && shift < 14 && ratio < 0.5 { score -= 0.35 }
                if p.scale == size && turn < 0.3 { score -= 0.1 }
              }
              let bonus = returning ? 0.9 : previous == nil ? 0 : 0.26
              if bonus > 0 && score > (best?.score ?? -9) - bonus && travels(held, pose, b, generous: returning, arrive: m.up) { score += bonus }
              if best == nil || score > best!.score { best = (score, candidate) }
            }
          }
        }
      }
    }
    if ranked.isEmpty { ranked = [(Moment(kind: "opening", key: "relief", x: 0, z: 9, eta: 0, weight: 0.3), 0)] }
    var next = best?.take ?? Take(moment: Moment(kind: "opening", key: "relief", x: 0, z: 9, eta: 0, weight: 0.3), scale: .wide, pose: (0, 9, 0.35, 0.5, 92), drift: 0.01, push: 0.006, began: time, length: 28, lead: 0)
    let smooth = next.post == nil && travels(held, next.pose, b, generous: returning, arrive: next.loft)
    if (previous != nil || returning || staged) && smooth {
      from = held
      lift = (0, 0)
      loftFrom = loft
      lensFrom = lens
      blendStart = time
      blendLength = glideTime(held, next.pose)
      next.length = min(Director.longest - 0.3, next.length + blendLength * 0.6)
      glides += 1
    } else {
      from = nil
      if previous != nil || returning || staged { cuts += 1 }
      lift = (0, 0)
      lens = next.lens
      if next.post == nil, next.scale == .close, !next.moment.cast.isEmpty, chance(serial * 71) > 0.35, let front = foreground(next.pose, b) {
        next.rack = front
        next.hold = 1.1 + 0.8 * chance(serial * 13)
      }
    }
    returning = false
    aim = (next.pose.x, next.pose.z, 0, 0)
    high = (next.loft, 0)
    if let id = next.moment.cast.first, next.post != nil, let q = tracks[id] {
      aim.vx = q.vx
      aim.vz = q.vz
      high.speed = q.vy
    }
    run = 0
    dark = 0
    lit = nil
    back = (0, 0)
    let place = next.post ?? { let e = eye(next.pose, next.loft); return SIMD3(e.x, e.y, e.z) }()
    views.append((place, SIMD3(next.pose.x, 0, next.pose.z)))
    if views.count > 10 { views.removeFirst() }
    if next.low { stooped = time }
    roll = 1
    take = next
    kind = next.moment.kind
    scale = next.scale
    visited[flank(next.pose.x, next.pose.z)] = time
    history.append((next.moment.key, next.scale, time, next.pose.x, next.pose.z, next.pose.angle))
    if history.count > 12 { history.removeFirst() }
    considered = time
  }

  private func stale(_ e: SIMD3<Double>, _ look: SIMD3<Double>, _ weight: Double) -> Double {
    var worst = 0.0
    for v in views.suffix(10) {
      let near = hypot(v.eye.x - e.x, v.eye.z - e.z), same = hypot(v.look.x - look.x, v.look.z - look.z)
      guard near < 26, same < 30 else { continue }
      worst = max(worst, 1.35 * (1 - near / 60))
    }
    return worst * min(1, max(0, (1.04 - weight) / 0.22))
  }
  private func bare(_ t: Take, _ b: Scene) -> Double {
    let e = eye(t.pose, t.loft), up = tan(t.lens * Double.pi / 360), wide = up * 1.6, far = t.pose.distance
    let sy = sin(t.pose.pitch), cy = cos(t.pose.pitch), sa = sin(t.pose.angle), ca = cos(t.pose.angle)
    var slab = 0.0
    for i in 0..<5 {
      for j in 0..<3 {
        let u = (Double(i) - 2) * 0.42 * wide, v = (Double(j) - 1) * 0.6 * up
        let flat: Double = cy + sy * v
        let dx: Double = ca * u - sa * flat
        let dy: Double = cy * v - sy
        let dz: Double = -sa * u - ca * flat
        for k in 1...7 {
          let q = far * 0.5 * Double(k) / 7
          if solid(e.x + dx * q, e.y + dy * q, e.z + dz * q, 0, b, sight: true) {
            slab += 1
            break
          }
        }
      }
    }
    var people = 0
    for u in bodies(b) {
      let x: Double = u.x - e.x, z: Double = u.z - e.z
      let along: Double = -(x * sa + z * ca), across: Double = abs(x * ca - z * sa)
      if along > 2, along < far * 2, across < along * wide * 0.9 { people += 1 }
    }
    let empty: Double = t.scale == .wide && people < 3 ? 0.3 : 0
    return max(0, slab / 15 - 0.2) * 0.9 + empty
  }

  private func posts(_ m: Moment, _ b: Scene, _ time: Double) -> [(Take, Double)] {
    guard let id = m.cast.first, let body = b.body(id) else { return [] }
    let q = tracks[id] ?? Track(x: body.x, z: body.z, y: body.y)
    let centre = body.y > 1 ? body.y : body.size * 0.55
    let path = [0.0, 2, 4, 7].map { s -> SIMD3<Double> in
      let x = body.x + q.vx * s * 0.85, z = body.z + q.vz * s * 0.85
      return SIMD3(x, level(x, z) + max(body.size * 0.4, centre + q.vy * s * 0.5), z)
    }
    let turn = facing(body.x, body.z), mid = path[1]
    var out = [(Take, Double)]()
    for (size, frame, glass) in [(Scale.close, 2.0, 40.0), (.wall, 3.6, 32), (.wide, 6.5, 44)] {
      let reach = max(9, frame * body.size * Director.stretch(glass))
      for i in 0..<11 {
        let angle = turn + 0.22 + 0.27 * Double(i)
        let x = mid.x + sin(angle) * reach, z = mid.z + cos(angle) * reach
        guard abs(x) < 185, z > -205, z < 130 else { continue }
        let floor = ground(x, z)
        for (k, y) in [floor + 2.1, floor + 7, max(floor + 3, mid.y - reach * 0.3), max(floor + 3, mid.y + reach * 0.18)].enumerated() {
          let e = SIMD3(x, y, z)
          guard !solid(x, y, z, 1.4, b) else { continue }
          var fine = true, near = 1e9
          for p in path {
            let v = p - e, far = (v * v).sum().squareRoot()
            near = min(near, far)
            if v.y / far > 0.88 || v.y / far < -0.75 || !open(e, p, b) { fine = false }
            if !fine { break }
          }
          guard fine, near > body.size * 1.15 else { continue }
          let first = path[0], v = e - first, far = (v * v).sum().squareRoot()
          let pose: Pose = (first.x, first.z, atan2(v.x, v.z), asin(v.y / far), far)
          var t = Take(moment: m, scale: size, pose: pose, drift: 0, push: 0, began: time, length: 28, lead: 0)
          t.lens = glass
          t.post = e
          t.loft = first.y - base(pose)
          out.append((t, k == 0 ? 0.12 : k == 3 ? 0.05 : 0))
        }
      }
    }
    return out
  }

  private func open(_ a: SIMD3<Double>, _ c: SIMD3<Double>, _ b: Scene) -> Bool {
    let v = c - a, steps = max(12, Int((v * v).sum().squareRoot() / 2))
    for i in 1..<steps {
      let p = a + v * (Double(i) / Double(steps))
      if solid(p.x, p.y, p.z, 0, b, sight: true) { return false }
    }
    return true
  }

  private func follow(_ t: Take, _ post: SIMD3<Double>, _ b: Scene, _ time: Double, _ dt: Double) -> Pose {
    if let id = t.moment.cast.first, let u = b.body(id), let q = tracks[id] {
      let w = 1.5, brake = 2.4, centre = u.y > 1 ? u.y : u.size * 0.55
      let gx = u.x + q.vx * brake / w, gz = u.z + q.vz * brake / w
      aim.vx += ((gx - aim.x) * w * w - brake * w * aim.vx) * dt
      aim.vz += ((gz - aim.z) * w * w - brake * w * aim.vz) * dt
      aim.x += aim.vx * dt
      aim.z += aim.vz * dt
      let goal = level(u.x, u.z) + centre + q.vy * brake / w
      if run == 0 { high.value = level(u.x, u.z) + centre }
      high.speed += ((goal - high.value) * w * w - brake * w * high.speed) * dt
      high.value += high.speed * dt
    }
    run += dt
    let v = post - SIMD3(aim.x, high.value, aim.z), far = max(4, (v * v).sum().squareRoot())
    let most = 0.6 * dt
    var angle = atan2(v.x, v.z), pitch = asin(max(-0.98, min(0.98, v.y / far)))
    if run > dt * 1.5 {
      angle = held.angle + min(most, max(-most, wrap(angle - held.angle)))
      pitch = held.pitch + min(most, max(-most, pitch - held.pitch))
    }
    let pose: Pose = (post.x - sin(angle) * cos(pitch) * far, post.z - cos(angle) * cos(pitch) * far, angle, pitch, far)
    loft = post.y - sin(pitch) * far - base(pose)
    lens = t.lens
    from = nil
    operate(t, time, dt)
    sharp = (pose.x, post.y - sin(pitch) * far, pose.z)
    return pose
  }

  static func glass(_ frame: Double, _ metres: Double) -> Double { atan(tan(24 * Double.pi / 180) * frame / metres) * 360 / Double.pi }

  static func stretch(_ lens: Double) -> Double { tan(24 * Double.pi / 180) / tan(lens * Double.pi / 360) }

  private func foreground(_ p: Pose, _ b: Scene) -> (x: Double, z: Double)? {
    let e = eye(p)
    let ax = (p.x - e.x) / p.distance, az = (p.z - e.z) / p.distance
    var best: (along: Double, x: Double, z: Double)?
    for u in bodies(b) {
      let along = (u.x - e.x) * ax + (u.z - e.z) * az
      let across = abs((u.x - e.x) * az - (u.z - e.z) * ax)
      if along > 4, along < p.distance * 0.68, across < along * 0.4, along < (best?.along ?? 1e9) { best = (along, u.x, u.z) }
    }
    return best.map { ($0.x, $0.z) }
  }

  private func relax(_ dt: Double) {
    let fade = exp(-dt * 3)
    sway = (sway.yaw * fade, sway.pitch * fade, sway.roll * fade)
    sharp = (held.x, level(held.x, held.z) + 1.4, held.z)
  }

  private func operate(_ t: Take, _ time: Double, _ dt: Double) {
    for c in cues where c.time > felt && c.time <= time && c.weight > 0.65 && hypot(c.x - aim.x, c.z - aim.z) < 32 {
      felt = c.time
      let near = max(0.2, 1 - hypot(c.x - aim.x, c.z - aim.z) / 32) * c.weight
      flinch.vp += 0.016 * near
      flinch.vy += (chance(Int(c.time * 10)) > 0.5 ? 0.012 : -0.012) * near
      draw = (min(1.6, max(-1.6, (c.x - aim.x) * 0.14)), min(1.6, max(-1.6, (c.z - aim.z) * 0.14)), time + 2.4)
    }
    flinch.vp += (-flinch.pitch * 34 - flinch.vp * 7) * dt
    flinch.vy += (-flinch.yaw * 30 - flinch.vy * 6.5) * dt
    flinch.pitch += flinch.vp * dt
    flinch.yaw += flinch.vy * dt
    let grip = (t.scale == .wide ? 0.35 : t.scale == .wall ? 0.7 : 1) * lens / 48 * 0.0014
    let s = time.truncatingRemainder(dividingBy: 10000)
    let yaw = sin(s * 0.83) * 0.55 + sin(s * 1.91 + 1.3) * 0.3 + sin(s * 4.3 + 0.4) * 0.1
    let pitch = sin(s * 0.67 + 2.1) * 0.5 + sin(s * 1.53 + 0.2) * 0.35 + sin(s * 5.1 + 2.6) * 0.1
    let bound = 0.18 * Double.pi / 180
    sway = (min(bound, max(-bound, yaw * grip + flinch.yaw)), min(bound, max(-bound, pitch * grip + flinch.pitch)), sin(s * 0.41 + 0.9) * grip * 0.35)
  }

  private func travels(_ a: Pose, _ b: Pose, _ battle: Scene, generous: Bool, arrive: Double = 0) -> Bool {
    let limit = generous ? 60.0 : 26.0
    guard hypot(a.x - b.x, a.z - b.z) < limit, abs(wrap(a.angle - b.angle)) < (generous ? 2 : 1), abs(log(a.distance / b.distance)) < (generous ? 2.2 : 0.85) else { return false }
    if glideTime(a, b) > 20 { return false }
    let start = eye(a, loft)
    let last = eye(b, arrive), reach = hypot(hypot(last.x - start.x, last.z - start.z), last.y - start.y)
    let steps = max(14, Int(reach / 1.1))
    for i in 1...steps {
      let u = Double(i) / Double(steps), p = mix(a, b, u), up = loft + (arrive - loft) * u, e = eye(p, up)
      if generous && hypot(e.x - start.x, e.z - start.z) < 3 { continue }
      if up > 0.5 ? solid(e.x, e.y, e.z, 1.4, battle) : blocked(p, battle) { return false }
    }
    return true
  }

  private func glideTime(_ a: Pose, _ b: Pose) -> Double {
    let p = eye(a), q = eye(b)
    let far = sqrt(pow(p.x - q.x, 2) + pow(p.y - q.y, 2) + pow(p.z - q.z, 2))
    return max(12, far * 1.9 / 4.6, abs(wrap(b.angle - a.angle)) * 1.9 / 0.19)
  }

  private func mix(_ a: Pose, _ b: Pose, _ t: Double) -> Pose {
    (a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t, a.angle + wrap(b.angle - a.angle) * t, a.pitch + (b.pitch - a.pitch) * t, a.distance * pow(b.distance / a.distance, t))
  }

  private func ease(_ t: Double) -> Double {
    let v = min(1, max(0, t))
    return v * v * v * (v * (v * 6 - 15) + 10)
  }

  private func wrap(_ a: Double) -> Double { atan2(sin(a), cos(a)) }

  private func glance(_ t: Take, _ age: Double) -> Pose {
    let run = age < 1.2 ? age * age / 2.4 : age - 0.6
    return (t.pose.x, t.pose.z, t.pose.angle + t.drift * 30 * (1 - exp(-run / 30)), t.pose.pitch, t.pose.distance * exp(-t.push * 20 * (1 - exp(-run / 20))))
  }

  private func compose(_ b: Scene, _ time: Double, _ dt: Double) -> Pose {
    guard let t = take else { return held }
    if let post = t.post { return follow(t, post, b, time, dt) }
    loft = t.loft
    var goal = (x: t.pose.x, z: t.pose.z)
    if mode == .approach { goal = (goal.x + drag.x, goal.z + drag.z) }
    if t.scale != .wide {
      let cast = t.moment.cast.compactMap { b.body($0) }.filter { $0.hp > 0 }
      if !cast.isEmpty {
        goal = (cast.reduce(0) { $0 + $1.x } / Double(cast.count) + t.way.x * t.lead, cast.reduce(0) { $0 + $1.z } / Double(cast.count) + t.way.z * t.lead)
        let reach = t.scale == .close ? 14.0 : 20.0
        let off = hypot(goal.x - t.pose.x, goal.z - t.pose.z)
        if off > reach { goal = (t.pose.x + (goal.x - t.pose.x) * reach / off, t.pose.z + (goal.z - t.pose.z) * reach / off) }
      }
    }
    if dark > 0, mode == .watch { goal = lit ?? (t.pose.x, t.pose.z) }
    if time < draw.until, dark == 0 {
      goal.x += draw.x
      goal.z += draw.z
    }
    let w = 0.95, brake = 1.56
    aim.vx += ((goal.x - aim.x) * w * w - brake * w * aim.vx) * dt
    aim.vz += ((goal.z - aim.z) * w * w - brake * w * aim.vz) * dt
    run += dt * roll
    var pose = glance(t, run)
    let ahead = glance(t, run + 0.9 * max(0.4, roll))
    let stuck = [0.45, 0.9].contains { s in
      let e = eye((aim.x + aim.vx * s, aim.z + aim.vz * s, ahead.angle, ahead.pitch, ahead.distance), loft)
      return solid(e.x, e.y, e.z, 1.1, b) || ground(e.x, e.z) + 1.6 > e.y
    }
    roll += ((stuck ? 0 : 1) - roll) * min(1, dt * (stuck ? 9 : 2.5))
    if roll < 0.02 { roll = stuck ? 0 : 0.02 }
    aim.x += aim.vx * dt * roll
    aim.z += aim.vz * dt * roll
    pose.x = aim.x
    pose.z = aim.z
    if let start = from {
      let u = (time - blendStart) / blendLength
      if u >= 1 {
        from = nil
        lens = t.lens
      } else {
        pose = mix(start, pose, ease(u))
        loft = loftFrom + (t.loft - loftFrom) * ease(u)
        lens = lensFrom * pow(t.lens / lensFrom, ease(u))
      }
    }
    operate(t, time, dt)
    if let front = t.rack, time - t.began < t.hold { sharp = (front.x, level(front.x, front.z) + 1.4, front.z) } else { sharp = (pose.x, level(pose.x, pose.z) + 1.4 + loft, pose.z) }
    retreat(&pose, b, dt)
    let eye = eye(pose, loft)
    var need = 0.0
    for u in bodies(b) {
      let d = max(abs(u.x - eye.x) - 1, abs(u.z - eye.z))
      need = max(need, t.low ? 4.3 * ease((4.6 - d) / 1.8) : 4.3 * ease((8.2 - d) / 3.2))
    }
    let extra = max(0, need + level(eye.x, eye.z) - eye.y)
    lift.speed += ((extra - lift.value) * 9 - 6 * lift.speed) * dt
    lift.value = max(0, lift.value + lift.speed * dt)
    if lift.value > 0.001 {
      let base = level(pose.x, pose.z) + Director.height(pose.distance)
      pose.pitch = max(pose.pitch, asin(min(0.95, (eye.y + lift.value - loft - base) / pose.distance)))
    }
    pose.x = min(Site.east - 4, max(Site.west + 4, pose.x))
    pose.z = min(Site.south - 3, max(Site.north + 4, pose.z))
    return pose
  }

  private func clearance(_ e: (x: Double, y: Double, z: Double), _ b: Scene) -> Double {
    var least = 99.0
    for u in b.bodies where u.hp > 0 {
      let up = abs(level(u.x, u.z) + u.up + 1 - e.y) - 1
      least = min(least, hypot(hypot(max(0, abs(u.x - e.x) - 3.1), max(0, abs(u.z - e.z) - 2.6)), max(0, up)))
    }
    return least
  }

  private func retreat(_ p: inout Pose, _ b: Scene, _ dt: Double) {
    func at(_ more: Double) -> (x: Double, y: Double, z: Double) {
      var q = p
      q.distance += more
      return eye(q, loft)
    }
    var want = 0.0
    if clearance(at(back.value), b) < 12 || back.value > 0.05 {
      var best = clearance(at(0), b)
      for more in [3.0, 6, 9, 12, 15, 18] where best < 12.5 {
        let e = at(more)
        if solid(e.x, e.y, e.z, 1.4, b) || ground(e.x, e.z) + 1.4 > e.y { break }
        let room = clearance(e, b)
        if room > best + 0.3 { (best, want) = (room, more) }
      }
    }
    let pull = min(0.95, max(-0.95, (want - back.value) * 0.6))
    back.speed += (pull - back.speed) * min(1, dt * 2.5)
    back.value = max(0, back.value + back.speed * dt)
    p.distance += back.value
  }

  private func pace(_ b: Scene, _ time: Double) {
    if let t = take, time - slowed > 75, b.winner == nil, t.scale != .wide, time - t.began > 1 {
      let near = { (x: Double, z: Double) in hypot(x - t.pose.x, z - t.pose.z) < 14 }
      let struck = cues.contains { ["gatefall", "breach", "hero"].contains($0.kind) && $0.weight >= 0.9 && abs(time - $0.time) < 0.3 && near($0.x, $0.z) }
      let clash = t.moment.kind == "contact" && t.moment.weight >= 0.9 && met.values.contains { abs(time - $0) < 0.15 }
      if struck || clash {
        slowed = time
        slowAt = time
      }
    }
    let age = time - slowAt
    tempo = age > 2.7 ? 1 : 1 - 0.62 * ease(age / 0.45) * (1 - ease((age - 1.6) / 1.1))
  }

  static func height(_ distance: Double) -> Double { min(2, 0.63 + distance * 0.035) }

  func eye(_ p: Pose, _ loft: Double = 0) -> (x: Double, y: Double, z: Double) {
    (p.x + sin(p.angle) * p.distance * cos(p.pitch), base(p) + loft + p.distance * sin(p.pitch), p.z + cos(p.angle) * p.distance * cos(p.pitch))
  }

  func place(_ wanted: CameraPose, guided: Bool = false) -> CameraPose {
    let p: Pose = (wanted.x, wanted.z, wanted.angle, wanted.pitch, wanted.distance)
    let s = place(p, guided: guided), v = s.eye - s.look, far = (v * v).sum().squareRoot()
    return CameraPose(x: s.look.x, z: s.look.z, rise: s.look.y, angle: p.angle, pitch: asin(v.y / far), distance: far)
  }

  func place(_ wanted: Pose, guided: Bool = false) -> (pose: Pose, eye: SIMD3<Double>, look: SIMD3<Double>) {
    var p = wanted
    p.pitch = min(1.48, max(0.035, p.pitch))
    p.distance = min(240, max(4, p.distance))
    p.x = min(Site.east - 4, max(Site.west + 4, p.x))
    p.z = min(Site.south - 3, max(Site.north + 4, p.z))
    let base = level(p.x, p.z) + Director.height(p.distance)
    var tilted = p
    for _ in 0..<2 {
      let e = eye(tilted), up = rise(tilted)
      if up > 0 { tilted.pitch = min(1.5, atan2(e.y + up - base, max(0.01, p.distance * cos(tilted.pitch)))) }
    }
    var e = eye(tilted)
    e.y += max(rise(tilted), guided ? 0 : crest(e))
    return (p, SIMD3(e.x, e.y, e.z), SIMD3(p.x, base, p.z))
  }

  func hit(from start: SIMD3<Double>, along ray: SIMD3<Double>) -> SIMD3<Double>? {
    var t = 0.0, last = 0.0
    while t < 520 {
      let p = start + ray * t, gap = p.y - ground(p.x, p.z)
      if gap <= 0 {
        var low = last, high = t
        for _ in 0..<12 {
          let m = (low + high) / 2, q = start + ray * m
          if q.y > ground(q.x, q.z) { low = m } else { high = m }
        }
        return start + ray * high
      }
      last = t
      t += max(0.4, gap * 0.45)
    }
    return nil
  }

  func prepare() {
    guard relief.isEmpty else { return }
    let w = Director.columns, h = Director.rows
    var fresh = [Double](repeating: 0, count: w * h)
    for j in 0..<h { for i in 0..<w { fresh[j * w + i] = terrain(Director.corner.x + Double(i) * Director.cell, Director.corner.z + Double(j) * Director.cell) } }
    var soft = fresh, spare = fresh
    for _ in 0..<2 {
      for j in 0..<h { for i in 0..<w { spare[j * w + i] = (soft[j * w + max(0, i - 1)] + soft[j * w + i] * 2 + soft[j * w + min(w - 1, i + 1)]) / 4 } }
      for j in 0..<h { for i in 0..<w { soft[j * w + i] = (spare[max(0, j - 1) * w + i] + spare[j * w + i] * 2 + spare[min(h - 1, j + 1) * w + i]) / 4 } }
    }
    relief = fresh
    smooth = soft
  }

  private func read(_ map: [Double], _ x: Double, _ z: Double) -> Double {
    let u = min(Double(Director.columns) - 1.001, max(0, (x - Director.corner.x) / Director.cell))
    let v = min(Double(Director.rows) - 1.001, max(0, (z - Director.corner.z) / Director.cell))
    let i = Int(u), j = Int(v), fu = u - Double(i), fv = v - Double(j), k = j * Director.columns + i
    let near = map[k] + (map[k + 1] - map[k]) * fu
    let far = map[k + Director.columns] + (map[k + Director.columns + 1] - map[k + Director.columns]) * fu
    return near + (far - near) * fv
  }

  func ground(_ x: Double, _ z: Double) -> Double {
    prepare()
    return read(relief, x, z)
  }

  func level(_ x: Double, _ z: Double) -> Double {
    prepare()
    return read(smooth, x, z)
  }

  private func rise(_ p: Pose) -> Double {
    let e = eye(p), look = level(p.x, p.z) + Director.height(p.distance)
    let steps = min(40, max(10, Int(p.distance / 3)))
    var need = 0.0
    for i in 1...steps {
      let t = Double(i) / Double(steps)
      let floor = ground(p.x + (e.x - p.x) * t, p.z + (e.z - p.z) * t) + 0.3 + 1.7 * t
      need = max(need, (floor - look - (e.y - look) * t) / t)
    }
    return need
  }

  private func crest(_ e: (x: Double, y: Double, z: Double)) -> Double {
    let base = ground(e.x, e.z)
    var top = masses?(e.x, e.z) ?? 0
    func skirt(_ gap: Double, _ height: Double) {
      let u = min(1, max(0, gap / 9))
      top = max(top, base + (height + 1.8) * (1 - u * u * (3 - 2 * u)))
    }
    for w in Site.walls { skirt(Site.distance(Site.Spot(e.x, e.z), w.from, w.to) - w.thickness / 2, w.height) }
    for w in Site.walls where w.ring == .outer { skirt(hypot(e.x - w.from.x, e.z - w.from.z) - 4.6, w.height + 9) }
    for o in Site.buildings { skirt(hypot(e.x - o.at.x, e.z - o.at.z) - hypot(o.width, o.depth) / 2, o.height) }
    return top - e.y
  }

  static func within(_ x: Double, _ z: Double) -> Bool {
    var inside = false
    for w in Site.walls where w.ring == .outer {
      if (w.from.z > z) != (w.to.z > z), x < (w.to.x - w.from.x) * (z - w.from.z) / (w.to.z - w.from.z) + w.from.x { inside.toggle() }
    }
    return inside
  }

  static func edge(_ x: Double, _ z: Double) -> (gap: Double, x: Double, z: Double, nx: Double, nz: Double, side: Site.Side) {
    var best = (gap: 1e9, x: 0.0, z: 0.0, nx: 0.0, nz: 1.0, side: Site.Side.south)
    for w in Site.walls where w.ring == .outer {
      let dx = w.to.x - w.from.x, dz = w.to.z - w.from.z, long = hypot(dx, dz)
      let t = min(1, max(0, ((x - w.from.x) * dx + (z - w.from.z) * dz) / (long * long)))
      let qx = w.from.x + dx * t, qz = w.from.z + dz * t, gap = hypot(x - qx, z - qz)
      guard gap < best.gap else { continue }
      var nx = dz / long, nz = -dx / long
      if nx * (qx - 0) + nz * (qz + 50) < 0 {
        nx = -nx
        nz = -nz
      }
      best = (gap, qx, qz, nx, nz, w.side)
    }
    return best
  }

  func facing(_ x: Double, _ z: Double) -> Double {
    let e = Director.edge(x, z)
    if Director.within(x, z) {
      if z > -46 { return 0 }
      return e.gap < 9 ? atan2(e.nx, e.nz) : z < -86 ? .pi : 0
    }
    if e.gap < 3 { return atan2(e.nx, e.nz) }
    let ax = (x - e.x) / e.gap, az = (z - e.z) / e.gap, blend = min(1, (e.gap - 3) / 12)
    return atan2(e.nx + (ax - e.nx) * blend, e.nz + (az - e.nz) * blend)
  }

  func flank(_ x: Double, _ z: Double) -> Site.Side {
    let turn = facing(x, z), ox = sin(turn), oz = cos(turn)
    return abs(oz) > 0.72 ? (oz > 0 ? .south : .north) : ox < 0 ? .west : .east
  }

  private func middle(_ x: Double, _ z: Double) -> (x: Double, z: Double) {
    if abs(x) < 62, z > -42 { return (0, 8) }
    let zone = Site.zones[region(x, z)]
    return (zone.at.x, zone.at.z)
  }

  private func clear(_ x: Double, _ z: Double) -> (x: Double, z: Double) {
    let e = Director.edge(x, z)
    var spot = (x: x, z: z)
    if e.gap < 5 {
      let out = Director.within(x, z) && e.gap > 1 ? -6.5 : 5.5
      spot = (e.x + e.nx * out, e.z + e.nz * out)
    }
    return (min(Site.east - 6, max(Site.west + 6, spot.x)), min(Site.south - 5, max(Site.north + 6, spot.z)))
  }

  private func parted(_ ax: Double, _ az: Double, _ bx: Double, _ bz: Double, _ b: Scene) -> Bool {
    for w in Site.walls {
      let rx = bx - ax, rz = bz - az, sx = w.to.x - w.from.x, sz = w.to.z - w.from.z
      let cross = rx * sz - rz * sx
      guard abs(cross) > 1e-9 else { continue }
      let t = ((w.from.x - ax) * sz - (w.from.z - az) * sx) / cross, u = ((w.from.x - ax) * rz - (w.from.z - az) * rx) / cross
      guard t > 0, t < 1, u > 0, u < 1 else { continue }
      let x = ax + rx * t, z = az + rz * t
      if !b.openings.contains(where: { $0.health <= 0 && hypot($0.x - x, $0.z - z) < $0.width / 2 + 1.5 }) { return true }
    }
    return false
  }

  func solid(_ x: Double, _ y: Double, _ z: Double, _ margin: Double, _ b: Scene, sight: Bool = false) -> Bool {
    let base = ground(x, z), over = y - base
    if over < (sight ? 0 : margin) { return true }
    if over > 24 + margin { return false }
    if !sight, let masses, Director.edge(x, z).gap > 11, y < masses(x, z) { return true }
    let spot = Site.Spot(x, z)
    if abs(x) < 66, z < 9, z > -108 {
      for w in Site.walls where over < w.height + margin + 1 {
        guard Site.distance(spot, w.from, w.to) < w.thickness / 2 + margin else { continue }
        let gap = sight ? b.openings.first { $0.health <= 0 && hypot($0.x - x, $0.z - z) < $0.width / 2 + w.thickness / 2 } : nil
        if let gap, gap.breach ? over > 3 : over < 4.4 { continue }
        return true
      }
      for w in Site.walls where w.ring == .outer && hypot(x - w.from.x, z - w.from.z) < 4.6 + margin && over < w.height + 9 + margin { return true }
    }
    for o in Site.buildings where over < o.height + margin {
      let dx = x - o.at.x, dz = z - o.at.z
      guard abs(dx) < 16, abs(dz) < 16 else { continue }
      let c = cos(o.heading), s = sin(o.heading)
      if abs(dx * c - dz * s) < o.width / 2 + margin, abs(dx * s + dz * c) < o.depth / 2 + margin { return true }
    }
    return false
  }

  private func blocked(_ p: Pose, _ b: Scene, _ loft: Double = 0) -> Bool {
    let e = eye(p, loft)
    if abs(e.x) > 190 || e.z < -215 || e.z > 165 { return true }
    return solid(e.x, e.y, e.z, 1.4, b) || (loft > 0.5 ? ground(e.x, e.z) + 2 > e.y : rise(p) > 0.05)
  }

  private func inspect(_ t: Take, _ b: Scene) -> Double? {
    var score = 0.0
    let frame = t.pose.distance / Director.stretch(t.lens)
    let half = tan(t.lens * Double.pi / 360) * 1.54
    let e = eye(t.pose, t.loft)
    let above = e.y - ground(e.x, e.z)
    if clearance(e, b) < Director.nearest + 0.5 { return nil }
    for u in bodies(b) {
      guard !t.moment.cast.contains(u.id), let q = tracks[u.id], hypot(q.vx, q.vz) > 0.25 else { continue }
      for s in [6.0, 12, 18, 24] {
        let dx = max(0, abs(u.x + q.vx * s - e.x) - 3.1), dz = max(0, abs(u.z + q.vz * s - e.z) - 2.6)
        if hypot(hypot(dx, dz), max(0, above - 2)) < 11 { return nil }
      }
    }
    for age in [0.0, 6, 13] where blocked(glance(t, age), b, t.loft) { return nil }
    let side = (x: cos(t.pose.angle), z: -sin(t.pose.angle))
    for (i, offset) in [0.0, -0.28, 0.28].enumerated() {
      let tx = t.pose.x + side.x * offset * frame, tz = t.pose.z + side.z * offset * frame
      let ty = max(ground(tx, tz), i == 0 || t.loft < 0.5 ? -1e9 : level(t.pose.x, t.pose.z)) + 1.4 + t.loft
      var hidden = false
      let steps = max(14, Int(t.pose.distance / 1.6))
      for k in 1..<steps where !hidden {
        let f = Double(k) / Double(steps)
        hidden = solid(e.x + (tx - e.x) * f, e.y + (ty - e.y) * f, e.z + (tz - e.z) * f, 0, b, sight: true)
      }
      if hidden {
        if i == 0 && t.scale != .wide { return nil }
        score -= i == 0 ? 0.4 : 0.07
      }
    }
    if t.scale != .wide, let id = t.moment.cast.first, let q = tracks[id], hypot(q.vx, q.vz) > 0.25 {
      let most = t.scale == .close ? 14.0 : 20.0
      for age in [6.0, 12, 18] {
        let go = min(age, most / hypot(q.vx, q.vz)), mx = q.vx * go, mz = q.vz * go
        let steps = max(14, Int(t.pose.distance / 1.6)), ty = level(t.pose.x + mx, t.pose.z + mz) + 1.4 + t.loft
        let ey = max(e.y, ground(e.x + mx, e.z + mz) + 1.6)
        var hidden = false
        for k in 0..<steps where !hidden {
          let f = Double(k) / Double(steps) * 0.96
          hidden = solid(e.x + mx + (t.pose.x - e.x) * f, ey + (ty - ey) * f, e.z + mz + (t.pose.z - e.z) * f, 0, b, sight: true)
        }
        if hidden { score -= age < 7 ? 0.4 : 0.22 }
      }
    }
    if t.scale != .wide {
      let ax = (t.pose.x - e.x) / t.pose.distance, az = (t.pose.z - e.z) / t.pose.distance
      for u in bodies(b) where !t.moment.cast.contains(u.id) {
        let along = (u.x - e.x) * ax + (u.z - e.z) * az
        let across = abs((u.x - e.x) * az - (u.z - e.z) * ax)
        if along > 0, along < t.pose.distance * 0.62, above < 6 {
          let edge = across / max(0.1, along * half)
          if across < 3 + along * half * 0.3 { score -= along < t.pose.distance * 0.2 ? 0.34 : 0.22 } else if edge < 1.15 { score += 0.09 }
        }
        if along > t.pose.distance * 0.62, along < t.pose.distance * 2.4, across < along * half { score += 0.025 }
      }
    }
    return score
  }
}
