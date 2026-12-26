import Cocoa
import SceneKit

extension Crowd.Event: SoundCrowdEvent {}
extension Crowd.Soldier: SoundCrowdSoldier {}

final class Game: NSObject, NSApplicationDelegate, NSWindowDelegate {
  var window: NSWindow!
  var field: Field!
  var hud: HUD!
  var battle = Battle(attacker: true)
  var guide = false
  var difficulty = 1
  var aiming = false
  var spectating = false
  let flight = Flight()
  var ally = Commander()
  static let sieging = true
  static let diary = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Vesper Reach/nights.json")
  var siege: Siege? { muster?.siege }
  var muster: Muster?
  var history = Nightfall.History.load(Game.diary)
  var written = false
  var before = Stage(), after = Stage()
  var carried = 0.0
  var crowd: Crowd?
  var watching = false
  var opening = 0
  var filming = !CommandLine.arguments.contains { $0.hasPrefix("--views=") }
  var complaint = ""
  var news: [Siege.Event] = []
  var seen = 0.0
  func moment(_ wall: Double) -> Moment {
    var m = Moment()
    m.stage = Sight.shared.veil(field.stage ?? after)
    m.siege = siege
    m.plan = muster?.plan
    m.masonry = muster?.masonry
    m.fire = muster?.fire
    m.news = Sight.shared.veil(news)
    m.time = m.stage.time
    m.dt = max(0, m.time - seen)
    if let link = muster?.beasts {
      m.beasts = link.poses(at: m.time)
      m.jets = link.jets
      m.trolls = link.trolls
    }
    m.wall = wall
    m.paused = paused
    m.eye = field.eye.simdWorldPosition
    m.forward = field.eye.simdWorldFront
    m.focus = SIMD3(Float(field.pose.x), Float(field.pose.rise), Float(field.pose.z))
    m.distance = field.distance
    m.sky = field.air
    m.chosen = selected
    m.quality = ScenePart.quality
    return m
  }
  func perform(_ wall: Double) {
    guard siege != nil else { return }
    var m = moment(wall)
    if let crowd {
      crowd.eye = Crowd.Eye(x: Double(m.eye.x), y: Double(m.eye.y), z: Double(m.eye.z))
      crowd.update(stage: field.stage ?? after, dt: m.dt)
      m.soldiers = Sight.shared.veil(crowd.soldiers)
      m.blows = Sight.shared.veil(crowd.events)
      if let fault = crowd.fault ?? crowd.badGround, fault != complaint { complaint = fault; NSLog("crowd: %@", fault) }
    }
    field.perform(m)
    seen = m.time
    news.removeAll(keepingCapacity: true)
  }
  func raise() {
    guard Game.sieging else { return }
    let made = Muster(
      seed: seed, attacker: side, difficulty: watching ? 1 : difficulty, beginning: watching ? 0 : opening, history: history,
      ground: { siteGround ? Double(groundHeight(Float($0), Float($1))) : Site.height($0, $1) },
      sky: { [unowned self] in self.field.sky.state })
    let next = made.siege
    Flames.night = next.start.seed
    next.spectating = true
    field.sky = Weather(seed: next.start.seed, length: next.start.tuning.length, storm: next.start.storm)
    muster = made
    history.begin(made.plan)
    keepDiary()
    written = false
    after = look(at: next)
    before = after
    carried = 0
    seen = after.time
    news = []
    crowd = CommandLine.arguments.contains("--nocrowd") ? nil : Crowd(seed: next.start.seed, ground: { Double(groundHeight(Float($0), Float($1))) })
    mirror(after)
    field.stage = after
    field.parts?.reset(moment(0))
  }
  func look(at siege: Siege) -> Stage {
    ScenePart.gaze?(siege, field.sky.state, watching) ?? Stage(siege) { Double(groundHeight(Float($0), Float($1))) }
  }
  func mirror(_ s: Stage) {
    while battle.units.count < s.figures.count { battle.units.append(battle.units[0]) }
    for f in s.figures {
      battle.units[f.id].id = f.id
      battle.units[f.id].attacker = f.attacker
      battle.units[f.id].kind = f.kind
      battle.units[f.id].lane = f.x < -15 ? 0 : f.x > 15 ? 2 : 1
      battle.units[f.id].x = f.x
      battle.units[f.id].z = f.z
      battle.units[f.id].hp = f.shown ? f.hp : 0
      battle.units[f.id].target = f.target
      battle.units[f.id].lastShot = f.lastShot
    }
    battle.gates = Array(s.gates.prefix(3))
    battle.remaining = s.remaining
    battle.winner = s.winner
  }
  func conduct(_ dt: Double) {
    guard let siege else { return }
    let step = 6 / Siege.rate
    carried = min(carried + dt * speed, step * 4)
    while carried >= step, siege.winner == nil {
      for _ in 0..<6 { siege.tick() }
      carried -= step
      field.sky.step(step)
      before = after
      after = look(at: siege)
      news += siege.drain()
    }
    record()
    field.ahead = siege.winner == nil ? carried : 0
    let now = Stage.between(before, after, carried / step)
    elapsed = now.time
    mirror(now)
    field.show(now, battle)
  }
  let sound = Soundscape()
  static let asked = CommandLine.arguments.first { $0.hasPrefix("--seed=") }.flatMap { UInt64($0.dropFirst(7)) }
  var seed = Game.asked ?? UInt64.random(in: 1...UInt64.max)
  var nights = 0
  var awake: NSObjectProtocol?
  lazy var score = ScorePlayer(seed: seed)
  var soundID = 0
  var artillery = Artillery()
  var commander = Commander()
  var observeAt = 0.0, orderAt = 12.0, shellAt = 24.0
  var canResume = false
  var side = true, menu = true, paused = true
  var selected = Set<Int>()
  var speed = 1.0, elapsed = 0.0, previous = 0.0, debt = 0.0
  var message = "", until = 0.0
  var lastHUD = 0.0
  var timer: Timer?
  var frames = 0
  lazy var pace = Pace { [weak self] _ in self?.tick() }
  let smoke = CommandLine.arguments.contains("--smoke")
  func applicationDidFinishLaunching(_ notification: Notification) {
    let bar = NSMenu()
    let appItem = bar.addItem(withTitle: "Vesper Reach", action: nil, keyEquivalent: "")
    let items = NSMenu()
    items.addItem(
      withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)),
      keyEquivalent: "f"
    ).keyEquivalentModifierMask = [.command, .control]
    items.addItem(
      withTitle: "Quit Vesper Reach", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    appItem.submenu = items
    NSApp.mainMenu = bar
    let size = NSScreen.main!.visibleFrame.size
    let rect = NSRect(
      x: 0, y: 0, width: min(1500, size.width * 0.94), height: min(940, size.height * 0.91))
    window = NSWindow(
      contentRect: rect, styleMask: [.titled, .closable, .resizable, .miniaturizable],
      backing: .buffered, defer: false)
    window.title = "Vesper Reach"
    window.contentMinSize = NSSize(width: 960, height: 620)
    window.center()
    window.delegate = self
    field = Field(frame: rect, options: nil)
    field.setup()
    if Game.sieging { field.loadParts() }
    field.showForm()
    field.reset(battle)
    hud = HUD(frame: rect, eye: field.eye, flight: flight)
    hud.siege = { [unowned self] in siege }
    hud.figures = { [unowned self] in field.stage?.figures ?? after.figures }
    hud.people = { [unowned self] wanted, take in
      guard let crowd else { return }
      for s in crowd.soldiers where s.company < 32 && wanted & (1 << UInt32(s.company)) != 0 && s.flags & 4 == 0 { take(Int(s.company), SIMD3(s.x, s.y, s.z)) }
    }
    hud.pose = { [unowned self] in field.pose }
    hud.move = { [unowned self] in field.fly($0) }
    hud.floor = { [unowned self] in field.cameraFloor($0, $1) }
    hud.state = { [unowned self] in
      HUD.State(paused: paused, speed: speed, menu: menu, resumable: canResume, difficulty: difficulty, watching: watching, best: watching ? filming : nil)
    }
    hud.beginnings = { Prelude.beginnings($0).map { (name: $0.name, line: $0.line) } }
    hud.calmChanged = { [unowned self] in field.cleanView = $0 }
    hud.act = { [unowned self] a in
      switch a {
      case .pause(let on): paused = on
      case .speed(let v): speed = v
      case .difficulty(let d): difficulty = d
      case .menu(let on):
        menu = on
        if on { canResume = siege != nil }
      case .begin(let attacker, let i):
        watching = attacker == nil
        opening = i
        filming = true
        start(attacker ?? true)
      case .best(let on): filming = on
      case .quit: NSApp.terminate(nil)
      }
    }
    hud.wantsLayer = true
    for view in [field as NSView, hud as NSView] {
      view.autoresizingMask = [.width, .height]
      window.contentView!.addSubview(view)
    }
    window.makeKeyAndOrderFront(nil)
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.rest() }
    window.makeFirstResponder(hud)
    NSApp.activate(ignoringOtherApps: true)
    sound.attachPlayback { [score] engine, bus, rate in
      try score.attach(engine: engine, bus: bus, rate: rate)
    }
    sound.onMix { [score] tension, duck, active in
      score.mix(tension: tension, duck: duck, active: active)
    }
    if !smoke || CommandLine.arguments.contains("--sound") { sound.start() }
    previous = CACurrentMediaTime()
    pace.start(field)
    if smoke {
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
        self.save("menu")
        self.start(false)
        self.start(true)
        if let siege = self.siege {
          let minutes = CommandLine.arguments.compactMap { $0.hasPrefix("--minute=") ? Double($0.dropFirst(9)) : nil }.first ?? 6
          while siege.clock < minutes * 60, siege.winner == nil {
            siege.tick()
            self.field.sky.step(siege.clock - self.field.sky.elapsed)
          }
          self.after = self.look(at: siege)
          self.before = self.after
          self.field.stage = self.after
          self.seen = self.after.time
          self.field.distance = 190
          self.field.aim()
          if let folder = CommandLine.arguments.first(where: { $0.hasPrefix("--views=") })?.dropFirst(8) {
            self.field.show(self.after, self.battle)
            self.tour(String(folder), Array(Game.views))
            return
          }
        } else {
          self.battle.step(34)
          self.elapsed = 34
        }
        self.paused = false
        self.speed = 2
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
          self.frames = 0
          self.field.parts?.clearCosts()
          let t = CACurrentMediaTime()
          let start = self.pace.read()
          DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            print(
              "FPS", Double(self.pace.read() - start) / (CACurrentMediaTime() - t), "size",
              self.field.convertToBacking(self.field.bounds).size)
            self.finishSmoke()
          }
        }
      }
    }
  }
  static let views: [(name: String, pose: CameraPose)] = [
    ("overview", CameraPose(x: 0, z: 0, rise: 2, angle: 0, pitch: 0.7, distance: 190)),
    ("mountain", CameraPose(x: 0, z: -50, rise: 20, angle: 0.5, pitch: 0.35, distance: 380)),
    ("field", CameraPose(x: 0, z: 25, rise: 2, angle: 0.35, pitch: 0.3, distance: 60)),
    ("foot", CameraPose(x: -18, z: 4, rise: 3, angle: 0.6, pitch: 0.05, distance: 14)),
    ("gate", CameraPose(x: 0, z: 2, rise: 3, angle: -0.4, pitch: 0.12, distance: 26)),
    ("walk", CameraPose(x: -15, z: 0, rise: Double(groundHeight(-15, 0)) + 7.6, angle: -1.2, pitch: 0.35, distance: 20)),
    ("west", CameraPose(x: -70, z: -40, rise: 15, angle: -1.5, pitch: 0.3, distance: 60)),
    ("east", CameraPose(x: 72, z: -35, rise: 4, angle: 1.4, pitch: 0.3, distance: 60)),
    ("pass", CameraPose(x: 8, z: -110, rise: 14, angle: .pi, pitch: 0.3, distance: 70)),
    ("wards", CameraPose(x: 0, z: -28, rise: 8, angle: 0.2, pitch: 0.5, distance: 45)),
    ("stream", CameraPose(x: 104, z: 34, rise: Double(groundHeight(104, 34)) + 0.5, angle: 3.0, pitch: 0.35, distance: 34)),
    ("barn", CameraPose(x: 70, z: 40, rise: 2, angle: 0.4, pitch: 0.2, distance: 24)),
    ("hud-overview", CameraPose(x: 0, z: 0, rise: 2, angle: 0, pitch: 0.7, distance: 190)),
    ("hud-field", CameraPose(x: 0, z: 25, rise: 2, angle: 0.35, pitch: 0.3, distance: 60)),
  ]
  func tour(_ folder: String, _ left: [(name: String, pose: CameraPose)]) {
    var left = left
    guard !left.isEmpty else {
      if !toured {
        toured = true
        tour(folder, Stills.people(field, after, crowd.map { Array($0.soldiers) } ?? []) + Stills.beasts(field, muster?.beasts.poses(at: after.time) ?? []))
      } else {
        NSApp.terminate(nil)
      }
      return
    }
    let next = left.removeFirst()
    field.fly(next.pose)
    if next.name.hasPrefix("hud-") { hud.wake() }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
      let picture = self.field.snapshot()
      let size = NSSize(width: 1500, height: 1500 * self.field.bounds.height / self.field.bounds.width)
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
      NSGraphicsContext.current?.imageInterpolation = .high
      picture.draw(in: NSRect(origin: .zero, size: size))
      if next.name.hasPrefix("hud-") {
        NSGraphicsContext.current?.cgContext.scaleBy(x: size.width / self.hud.bounds.width, y: size.height / self.hud.bounds.height)
        self.hud.draw(self.hud.bounds)
      }
      NSGraphicsContext.restoreGraphicsState()
      try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
      try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/" + next.name + ".png"))
      print("view", next.name, "soldier detail", ArmyPart.detail)
      self.tour(folder, left)
    }
  }
  var toured = false
  func finishSmoke() {
    print("timer ticks", self.frames, "simulated", self.elapsed, "soldiers", crowd?.soldiers.count ?? 0)
    field.parts?.report()
    self.save("play")
    NSApp.terminate(nil)
  }
  func save(_ name: String) {
    let img = field.snapshot()
    let composed = NSImage(size: field.bounds.size)
    composed.lockFocus()
    img.draw(in: field.bounds)
    hud.draw(hud.bounds)
    composed.unlockFocus()
    if let data = composed.tiffRepresentation,
      let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
    {
      try? png.write(to: URL(fileURLWithPath: "/tmp/vesper-\(name).png"))
    }
  }
  func look(_ dx: Double, _ dy: Double) {
    guard !menu else { return }
    field.fly(flight.look(field.pose, dx: dx, dy: dy))
  }
  func windowDidResignKey(_ notification: Notification) { flight.stop() }
  func windowDidMiniaturize(_ notification: Notification) { if !smoke { rest() } }
  func applicationDidHide(_ notification: Notification) { if !smoke { rest() } }
  func rest() {
    paused = true
    flight.stop()
    stayAwake()
  }
  func record() {
    guard !written, let made = muster, let ending = made.siege.ending else { return }
    written = true
    history.end(made.plan.record.seed, ending)
    keepDiary()
  }
  func keepDiary() {
    if !smoke { try? history.save(Game.diary) }
  }
  func stayAwake() {
    let needed = siege != nil && siege?.winner == nil && !menu && !paused
    if needed, awake == nil {
      awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "A night is running")
    } else if !needed, let held = awake {
      ProcessInfo.processInfo.endActivity(held)
      awake = nil
    }
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  func start(_ attacking: Bool) {
    canResume = false
    side = attacking
    battle = Battle(attacker: side, difficulty: difficulty)
    artillery = Artillery()
    commander = Commander()
    ally = Commander()
    aiming = false
    spectating = false
    observeAt = 0
    orderAt = 12
    shellAt = 24
    menu = false
    selected = []
    elapsed = 0
    debt = 0
    speed = 1
    paused = true
    until = 0
    sound.reset()
    if nights > 0, Game.asked == nil { seed = UInt64.random(in: 1...UInt64.max) }
    nights += 1
    UserDefaults.standard.set(String(seed), forKey: "lastSeed")
    print("night \(nights) seed \(seed)")
    fflush(stdout)
    field.sky = Weather(seed: seed, length: Game.sieging ? Siege.Start().tuning.length : Battle.duration)
    field.ahead = 0
    raise()
    field.stage = siege == nil ? nil : after
    field.reset(battle)
    if siege != nil { field.show(after, battle) }
    overview()
  }
  func overview() {
    field.objective.isHidden = menu
    flight.stop()
    field.sweeping = menu
    field.rise = 0
    field.focusX = 0
    field.focusZ = menu ? 0 : side ? 9 : 4
    field.angle = menu ? 0.36 : side ? 0 : .pi
    field.pitch = menu ? 0.25 : 0.89
    field.distance = menu ? 100 : 115
    field.aim()
  }
  var artilleryStatus: String {
    if aiming { return "Choose a target" }
    let wait = artillery.wait(side, elapsed)
    return wait > 0 ? "Catapult  \(Int(ceil(wait)))s" : "Catapult ready"
  }
  func toggleAim() {
    guard !menu, battle.winner == nil else { return }
    let wait = artillery.wait(side, elapsed)
    if !aiming && wait > 0 {
      announce("Catapult ready in \(Int(ceil(wait)))s")
      return
    }
    aiming.toggle()
  }
  func fire(at p: CGPoint) {
    guard let t = field.target(at: p) else {
      announce("Choose a point on the battlefield")
      return
    }
    guard artillery.fire(attacker: side, x: t.x, y: t.y, z: t.z, time: elapsed) else { return }
    field.engines.launch(attacker: side, target: SCNVector3(t.x, t.y, t.z), time: elapsed)
    hearLaunch(side, SIMD3(Float(t.x), Float(t.y), Float(t.z)))
    aiming = false
    announce(paused ? "Shot ready  •  resume to fire" : "Shot away")
  }
  func drawAim(in view: NSView) {
    guard let window = view.window else { return }
    let p = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
    guard let t = field.target(at: p) else { return }
    let path = NSBezierPath()
    for i in 0...40 {
      let a = Double(i) / 40 * 2 * Double.pi
      let wall = t.y > 0.2
      let spot = SCNVector3(
        t.x + cos(a) * (wall ? 1.6 : Artillery.radius), wall ? t.y + sin(a) * 1.6 : 0.2,
        wall ? t.z : t.z + sin(a) * Artillery.radius)
      guard let q = field.point(spot) else { return }
      if i == 0 { path.move(to: q) } else { path.line(to: q) }
    }
    gold.setStroke()
    path.lineWidth = 2
    path.stroke()
  }
  func toggleSpectating() {
    spectating.toggle()
    aiming = false
    selected = []
  }
  func focusSelection() {
    let chosen = selected.map { battle.units[$0] }
    guard !chosen.isEmpty else { return }
    field.focusX = chosen.map(\.x).reduce(0, +) / Double(chosen.count)
    field.focusZ = chosen.map(\.z).reduce(0, +) / Double(chosen.count)
    field.rise = Double(groundHeight(Float(field.focusX), Float(field.focusZ)))
    field.distance = min(field.distance, 38)
    field.pitch = 0.42
    field.aim()
  }
  func advanceSystems() {
    if elapsed >= observeAt {
      observeAt += 1
      commander.observe(battle, time: elapsed)
    }
    if elapsed >= orderAt {
      orderAt += 12
      if side, let plan = commander.recommendation(battle) { battle.command(plan.ids, lane: plan.lane) }
    }
    if elapsed >= shellAt {
      shellAt += 24
      if let t = commander.artillery(battle) {
        let wall = abs(t.z) < 1
        let y = wall ? 4.0 : 0.0, z = wall ? 2.4 : t.z
        if artillery.fire(attacker: !side, x: t.x, y: y, z: z, time: elapsed) {
          field.engines.launch(attacker: !side, target: SCNVector3(t.x, y, z), time: elapsed)
          hearLaunch(!side, SIMD3(Float(t.x), Float(y), Float(z)))
        }
      }
    }
    for hit in artillery.step(battle, time: elapsed) {
      field.impact(hit, time: elapsed)
      let at = SIMD3(Float(hit.shell.x), Float(hit.shell.y), Float(hit.shell.z))
      hear(.stoneImpact, at, 1)
      if hit.destroyed {
        hear(.wallCollapse, at, 1)
        hear(.rubbleSettle, at, 0.7)
      }
    }
  }
  func hear(_ cue: SoundCue, _ point: SIMD3<Float>, _ energy: Float) {
    soundID += 1
    sound.handle(cue, at: point, energy: energy, id: soundID)
  }
  func hearLaunch(_ attacker: Bool, _ target: SIMD3<Float>) {
    let at = SIMD3<Float>(0, 3, attacker ? 52 : -18)
    hear(.catapultRelease, at, 0.9)
    hear(.boulderFlight, (at + target) / 2 + SIMD3(0, 12, 0), 0.6)
  }
  var scorePhase: ScorePhase {
    if menu || elapsed == 0 { return .council }
    if let winner = battle.winner { return winner == side ? .victory : .defeat }
    if siege != nil { return after.remaining < 120 ? .dawn : after.lull ? .lull : .night }
    return battle.remaining < min(120, Battle.duration * 0.15) ? .dawn : .night
  }
  func listen() {
    let camera = field.eye
    let watch = siege == nil ? 1 + Int(5 * elapsed / Battle.duration) : after.watch
    sound.setPhase(watch: min(5, max(1, watch)), lull: siege != nil && after.lull)
    score.set(phase: scorePhase, watch: watch, army: side ? .attackers : .defenders)
    if siege != nil {
      let now = field.sky.state
      if let crowd, !paused { sound.crowd(events: Sight.shared.veil(crowd.events), soldiers: Sight.shared.veil(crowd.soldiers), eye: camera.simdWorldPosition) }
      sound.update(
        stage: Sight.shared.veil(field.stage ?? after), eye: camera.simdWorldPosition, forward: camera.simdWorldFront,
        lookDistance: field.distance, rain: now.rain, wind: now.wind,
        paused: paused || menu, room: false)
      return
    }
    sound.update(
      battle, time: elapsed, eye: camera.simdWorldPosition, forward: camera.simdWorldFront,
      paused: paused || menu, inKeep: false)
  }
  func announce(_ s: String) {
    message = s
    until = CACurrentMediaTime() + 2
  }
  func command(_ i: Int, rally: Bool = false) {
    if rally {
      if battle.cooldown > 0 {
        announce("Rally is recharging")
        return
      }
      battle.rally(i)
      if battle.cooldown == 0 {
        announce("No companies assigned here")
        return
      }
      announce("Rally  •  " + lanes[i])
    } else {
      guard !selected.isEmpty else {
        announce("Select a company first")
        return
      }
      battle.order(Array(selected).sorted(), lane: i)
      announce("Orders issued  •  " + lanes[i])
    }
  }
  func tick() {
    let now = CACurrentMediaTime()
    let dt = min(0.5, now - previous)
    previous = now
    frames += 1
    stayAwake()
    if menu {
      if !canResume { field.sky.step(min(dt, 0.05)) }
      field.angle = 0.32 + sin(now * 0.08) * 0.13
      field.aim()
    } else if siege != nil {
      if !paused { conduct(dt) }
    } else if !paused && battle.winner == nil {
      debt = min(debt + dt * speed, 12.0 / 60)
      while debt >= 1 / 60 && battle.winner == nil {
        battle.step(1 / 60)
        field.sky.step(1 / 60)
        elapsed += 1 / 60
        advanceSystems()
        debt -= 1 / 60
      }
      selected = selected.filter { battle.units[$0].hp > 0 }
    }
    if !menu { hud.step(dt) }
    if !menu, siege != nil, watching, filming, let film = DirectorPart.live {
      if !paused, let next = film.pose(moment(now), camera: field.pose) {
        field.sweeping = false
        field.pose = next
        field.guided = true
        field.aim()
        field.guided = false
      }
    }
    if !menu && siege == nil { field.sync(battle, selected, elapsed) }
    if !menu { perform(now) }
    field.weather(now)
    listen()
    if now - lastHUD > 1 / 32 {
      hud.needsDisplay = true
      lastHUD = now
    }
  }
}

let app = NSApplication.shared
let game = Game()
app.setActivationPolicy(.regular)
app.delegate = game
app.run()
