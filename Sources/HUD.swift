import Cocoa
import SceneKit

let ink = NSColor(srgbRed: 0.039, green: 0.067, blue: 0.086, alpha: 1)
let ivory = NSColor(srgbRed: 1, green: 0.961, blue: 0.851, alpha: 1)
let ordered = NSColor(srgbRed: 1, green: 0.831, blue: 0.486, alpha: 1)
let muted = NSColor(srgbRed: 0.788, green: 0.8, blue: 0.776, alpha: 1)
let amber = NSColor(srgbRed: 1, green: 0.769, blue: 0.329, alpha: 1)

enum Mark {
  static let ember = NSColor(srgbRed: 0.839, green: 0.227, blue: 0.125, alpha: 1)
  static let tide = NSColor(srgbRed: 0.082, green: 0.502, blue: 0.475, alpha: 1)
  static let emberLine = NSColor(srgbRed: 1, green: 0.541, blue: 0.431, alpha: 1)
  static let tideLine = NSColor(srgbRed: 0.404, green: 0.878, blue: 0.831, alpha: 1)
  static let art = [
    "menu": "M 2 4.5 H 14 M 2 8 H 14 M 2 11.5 H 14",
    "close": "M 4 4 L 12 12 M 12 4 L 4 12",
    "pause": "M 5.5 3.5 V 12.5 M 10.5 3.5 V 12.5",
    "play": "M 5 3 L 12.5 8 L 5 13 Z",
    "map": "M 2 4 L 6 2.5 L 10 4 L 14 2.5 V 12 L 10 13.5 L 6 12 L 2 13.5 Z M 6 2.5 V 12 M 10 4 V 13.5",
    "eye": "M 1.5 8 C 4 4 12 4 14.5 8 C 12 12 4 12 1.5 8 Z O 8 8 1.8",
    "reports": "M 3 2.5 H 13 V 13.5 H 3 Z M 5.5 6 H 10.5 M 5.5 9 H 9",
    "down": "M 4.5 6.5 L 8 10 L 11.5 6.5",
    "right": "M 6.5 4 L 10.5 8 L 6.5 12",
    "more": "M 3.5 8 H 3.6 M 8 8 H 8.1 M 12.5 8 H 12.6",
    "sent": "O 8 8 5",
    "knot": "M 3 11.5 C 5 4 11 4 9.5 8.5 C 8.5 12 4.5 10.5 6.5 7 C 8.5 3.5 12 5.5 13 11.5",
    "received": "O 8 8 5 M 8 3 V 13 M 10 3.8 V 12.2 M 12 5.4 V 10.6",
    "moving": "M 2.5 8 H 13 M 9 4 L 13 8 L 9 12",
    "done": "M 3 8.5 L 6.5 12 L 13 4.5",
    "blocked": "M 2.5 8 H 10.5 M 13 3.5 V 12.5",
    "warn": "M 8 2.5 L 14.5 13.5 H 1.5 Z M 8 6.5 V 9.5 M 8 11.6 V 11.7",
    "engine": "M 2.5 13 H 13.5 M 4.5 13 L 8 8.5 L 11.5 13 M 12.5 10.5 L 4 4.5 O 4 4.5 1.7",
    "venn": "M 3 10.5 L 8 5 L 13 10.5",
    "rusk": "M 3 6 H 13 M 5 6 V 12 M 11 6 V 12",
    "coil": "M 12 5.5 C 9.5 2 3 3 3 8 C 3 13 9.5 14 12 10.5",
    "ashe": "M 4.5 4.5 H 11.5 V 11.5 H 4.5 Z",
    "carrow": "M 2.5 7 Q 5.2 4 8 7 Q 10.8 10 13.5 7 M 2.5 11 Q 5.2 8 8 11 Q 10.8 14 13.5 11",
    "thule": "M 4 11 H 12 L 11 9.5 V 7 C 11 3 5 3 5 7 V 9.5 Z M 8 11 V 13",
    "vey": "M 8 4 V 12 M 4 8 H 12",
    "orrel": "M 5 4 V 12 M 8 4 V 12 M 11 4 V 12",
    "emberCloth": "M 1 1 H 23 V 29 L 12 21 L 1 29 Z",
    "tideCloth": "M 1 1 H 23 V 20 C 23 32 1 32 1 20 Z",
    "compass": "M 8 1.8 L 11 13 L 8 10.8 L 5 13 Z",
  ]
  private static var made = [String: CGPath]()

  static func path(_ name: String) -> CGPath {
    if let p = made[name] { return p }
    let words = (art[name] ?? "").split(separator: " ")
    let path = CGMutablePath()
    var i = 0
    var at = CGPoint.zero
    func number() -> CGFloat {
      i += 1
      return CGFloat(Double(words[i - 1]) ?? 0)
    }
    func point() -> CGPoint {
      let x = number()
      return CGPoint(x: x, y: number())
    }
    while i < words.count {
      let word = words[i]
      i += 1
      switch word {
      case "M":
        at = point()
        path.move(to: at)
      case "L":
        at = point()
        path.addLine(to: at)
      case "H":
        at.x = number()
        path.addLine(to: at)
      case "V":
        at.y = number()
        path.addLine(to: at)
      case "C":
        let a = point()
        let b = point()
        at = point()
        path.addCurve(to: at, control1: a, control2: b)
      case "Q":
        let a = point()
        at = point()
        path.addQuadCurve(to: at, control: a)
      case "O":
        let c = point()
        let r = number()
        path.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
      default: path.closeSubpath()
      }
    }
    made[name] = path
    return path
  }

  static func draw(_ name: String, _ c: CGPoint, _ size: CGFloat, _ color: NSColor, _ width: CGFloat = 1.75, turn: CGFloat = 0) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.saveGState()
    ctx.translateBy(x: c.x, y: c.y)
    ctx.rotate(by: turn)
    ctx.scaleBy(x: size / 16, y: -size / 16)
    ctx.translateBy(x: -8, y: -8)
    ctx.addPath(path(name))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(width)
    ctx.setStrokeColor(color.cgColor)
    if name == "play" {
      ctx.setFillColor(color.cgColor)
      ctx.drawPath(using: .fillStroke)
    } else {
      ctx.strokePath()
    }
    ctx.restoreGState()
  }

  static func flag(_ attacker: Bool, _ device: String, _ corner: CGPoint, edge: Bool = true) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.saveGState()
    ctx.translateBy(x: corner.x, y: corner.y + 30)
    ctx.scaleBy(x: 1, y: -1)
    ctx.addPath(path(attacker ? "emberCloth" : "tideCloth"))
    ctx.setFillColor((attacker ? ember : tide).cgColor)
    ctx.setStrokeColor(ivory.cgColor)
    ctx.setLineWidth(1.5)
    ctx.setLineJoin(.round)
    ctx.drawPath(using: edge ? .fillStroke : .fill)
    ctx.restoreGState()
    draw(device, CGPoint(x: corner.x + 12, y: corner.y + 19), 16, .white, 2.2)
  }

  static func foe(_ attacker: Bool, _ r: CGRect) -> CGPath {
    guard attacker else { return CGPath(ellipseIn: r, transform: nil) }
    let p = CGMutablePath()
    p.addLines(between: [
      CGPoint(x: r.midX, y: r.maxY + 1), CGPoint(x: r.maxX + 1, y: r.midY), CGPoint(x: r.midX, y: r.minY - 1),
      CGPoint(x: r.minX - 1, y: r.midY),
    ])
    p.closeSubpath()
    return p
  }
}

final class Plate: CALayer {
  static var paints = 0
  var key = ""
  var pass = 0
  var paint: (() -> Void)?
  override func action(forKey event: String) -> CAAction? { nil }
  override func draw(in ctx: CGContext) {
    Plate.paints += 1
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    paint?()
    NSGraphicsContext.restoreGraphicsState()
  }
}

final class Line: CAShapeLayer {
  var pass = 0
  override func action(forKey event: String) -> CAAction? { nil }
}

final class SpokenControl: NSAccessibilityElement {
  var press: (() -> Void)?
  override func accessibilityPerformPress() -> Bool {
    guard let press, isAccessibilityEnabled() else { return false }
    press()
    return true
  }
}

final class HUD: NSView {
  struct Control {
    var id: String
    var rect: NSRect
    var spoken: String
    var enabled = true
    var twice: (() -> Void)?
    var run: () -> Void
  }
  struct Body {
    var id: Int
    var attacker: Bool
    var x: Double
    var y: Double
    var z: Double
  }
  enum Look { case plain, on, lit, line, off }

  enum Act { case pause(Bool), speed(Double), difficulty(Int), begin(attacker: Bool?, beginning: Int), menu(Bool), best(Bool), quit }
  struct State {
    var paused = true
    var speed = 1.0
    var menu = true
    var resumable = false
    var difficulty = 1
    var watching = false
    var best: Bool?
  }
  let eye: SCNNode
  let flight: Flight
  var siege: (() -> Siege?) = { nil }
  var figures: (() -> [Stage.Figure]) = { [] }
  var toWorld: ((SIMD3<Double>) -> SIMD3<Double>)?
  var toBattle: ((CGPoint) -> SIMD2<Double>?)?
  var people: ((UInt32, (Int, SIMD3<Float>) -> Void) -> Void)?
  let hem = Hem()
  var wills: ((Siege) -> [Will]) = { _ in [] }
  var reply: ((Siege, Int, Bool) -> Bool) = { _, _, _ in false }
  private var perch: (id: Int, spot: Int)?
  private var balk = ""
  private(set) var council: (schemes: [Scheme], at: Int, since: Double, routes: [[SIMD3<Double>]])?
  private(set) var asked: (will: Will, seen: Bool)?
  private var hemmed = Set<Int>()
  private var hemAt = -1.0
  var state: (() -> State) = { State() }
  var pose: (() -> CameraPose)!
  var move: ((CameraPose) -> Void)!
  var act: ((Act) -> Void) = { _ in }
  var beginnings: ((Bool) -> [(name: String, line: String)]) = { _ in [] }
  private var now = State()
  private var guiding = false
  private var leading = false
  private var mark = 0
  private var pointedAt = CGPoint(x: -1, y: -1)
  private var opened: Double?
  private var ways = [String]()
  private var side: Bool { command?.attacker ?? true }

  init(frame: NSRect, eye: SCNNode, flight: Flight) {
    self.eye = eye
    self.flight = flight
    super.init(frame: frame)
    wantsLayer = true
  }
  required init?(coder: NSCoder) { nil }
  private(set) var command: Command?
  var mapBlend: ((Double) -> Void)?
  var cameraMoved: (() -> Void)?
  var ground: (Double, Double) -> Double = { Double(groundHeight(Float($0), Float($1))) }
  var floor: (Double, Double) -> Double = {
    max(Double(groundHeight(Float($0), Float($1))) + 1.5, fortressClearance(x: $0, z: $1, margin: 0.8))
  }
  var pointer: CGPoint?
  var topInset: CGFloat?
  var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  var strong =
    NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
  var stay = UserDefaults.standard.bool(forKey: "keepControls")
  private(set) var sight = Vista()
  private(set) var controls = [Control]()
  private(set) var flags = [Int: NSRect]()
  private var taken = [NSRect]()
  private(set) var pointed: (aim: Aimed, offer: Offer)?
  private(set) var shown = true
  private(set) var words = ""
  private var wordsUntil = 0.0
  private var dimmed = false
  private var greatAt = -100.0
  private var awake = 0.0
  private var input = 0.0
  private var gestured = -1.0
  private var letGo = -10.0
  private var endedAt: Double?
  private var headed = false
  private var queue = [Command.Word]()
  private(set) var calm = false
  var calmChanged: ((Bool) -> Void)?
  var touched: (() -> Void)?
  var memory = UserDefaults.standard
  private var calmAt = -1.0
  private var veiled = false
  private let lone = CALayer()
  private var slid = 0.0
  private var sliding = false
  private var keptAwake: NSObjectProtocol?
  private var changes = -1
  private let chrome = CALayer()
  private let world = CALayer()
  private var plates = [String: Plate]()
  private var lines = [String: Line]()
  private var pass = 0
  private var hover = CGPoint(x: -1, y: -1)
  private var rest = CGPoint(x: -1, y: -1)
  private var pressed: String?
  private var anchor: CGPoint?
  private var anchorSoil: SIMD2<Double>?
  private enum First { case control(String), company(Int, wing: Int?), engines, aim(Aimed), nothing }
  private var first = First.nothing
  private var dragging = false
  private var dragAt = CGPoint.zero
  private var settled: (view: Vista, rect: NSRect)?
  private var trails = [(id: Int, title: String, until: Double)]()
  var bodies = [Body]()
  private var focused: String?
  private var spoken = [String: SpokenControl]()
  private var contours: [[(SIMD3<Double>, SIMD3<Double>)]]?
  private var kept: Vista?

  private var placed: CameraPose?
  private var pull = 0.0
  private let cruise = Flight()
  private var secondary: (at: CGPoint, looked: Bool)?
  private var fieldView: Vista?
  private var goingToMap = false
  private var clock: Timer?
  private var glide: (from: Vista, to: Vista, began: Double, length: Double)?
  private var glideMuted = false
  private var pinched = 0.0
  private var twisted = 0.0
  private var pinching = false
  private var twisting = false
  private var rate = (zoom: 0.0, turn: 0.0)
  private var easing: (began: Double, at: CGPoint)?
  private var slidAt = 0.0
  private var parked = Set<UInt16>()
  private var looking = false

  override var acceptsFirstResponder: Bool { true }
  override var isOpaque: Bool { false }
  override var wantsUpdateLayer: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
  override func updateLayer() { refresh() }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    NotificationCenter.default.removeObserver(self)
    if let window {
      NotificationCenter.default.addObserver(
        self, selector: #selector(lostFocus), name: NSWindow.didResignKeyNotification, object: window)
    }
  }
  @objc private func lostFocus() {
    release()
    parked = []
    flight.stop()
    cruise.stop()
    needsDisplay = true
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    let scale = window?.backingScaleFactor ?? 2
    for p in plates.values {
      p.contentsScale = scale
      p.setNeedsDisplay()
    }
  }
  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    needsDisplay = true
  }
  override func draw(_ dirtyRect: NSRect) {
    refresh()
    for p in plates.values where !p.isHidden { p.displayIfNeeded() }
    if let ctx = NSGraphicsContext.current?.cgContext { layer?.render(in: ctx) }
  }

  private func stack(_ l: CALayer, _ on: CALayer) {
    let all = on.sublayers ?? []
    on.insertSublayer(l, at: UInt32(all.firstIndex { $0.zPosition > l.zPosition } ?? all.count))
  }
  private func plate(
    _ id: String, _ frame: NSRect, _ key: String, _ z: CGFloat, field: Bool = false, on layer: CALayer? = nil, alpha: Float = 1, _ paint: @escaping () -> Void
  ) {
    let p: Plate
    if let old = plates[id] {
      p = old
    } else {
      p = Plate()
      p.isHidden = true
      p.contentsScale = window?.backingScaleFactor ?? 2
      p.zPosition = z
      plates[id] = p
      stack(p, layer ?? (field ? world : chrome))
    }
    let place = NSRect(x: frame.minX.rounded(), y: frame.minY.rounded(), width: frame.width.rounded(.up), height: frame.height.rounded(.up))
    p.isHidden = false
    let resized = p.bounds.size != place.size
    if p.frame != place { p.frame = place }
    if p.opacity != alpha { p.opacity = alpha }
    p.pass = pass
    if p.key != key || resized {
      p.key = key
      p.paint = paint
      p.setNeedsDisplay()
    }
  }

  private func line(
    _ id: String, _ path: CGPath?, _ stroke: NSColor?, width: CGFloat = 2, dash: [NSNumber]? = nil,
    fill: NSColor? = nil, z: CGFloat = 1, alpha: Double = 1
  ) {
    guard let path else { return }
    let l: Line
    if let old = lines[id] {
      l = old
    } else {
      l = Line()
      l.zPosition = z
      l.lineCap = .round
      l.lineJoin = .round
      lines[id] = l
      stack(l, world)
    }
    l.pass = pass
    l.isHidden = false
    l.opacity = Float(alpha)
    l.path = path
    l.strokeColor = stroke?.cgColor
    l.fillColor = fill?.cgColor
    l.lineWidth = width
    l.lineDashPattern = dash
  }

  private func font(_ size: CGFloat, _ weight: NSFont.Weight = .medium, serif: Bool = false) -> NSFont {
    let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    guard serif, let d = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.serif)
    else { return base }
    return NSFont(descriptor: d, size: size) ?? base
  }
  private func wide(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight = .medium) -> CGFloat {
    ceil((s as NSString).size(withAttributes: [.font: font(size, weight)]).width)
  }
  private func text(
    _ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: NSColor = ivory,
    _ weight: NSFont.Weight = .medium, align: CGFloat = 0, fit: CGFloat = .infinity, serif: Bool = false, wrap: CGFloat? = nil
  ) {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byTruncatingTail
    let a = NSAttributedString(
      string: s,
      attributes: [
        .font: font(size, weight, serif: serif), .foregroundColor: color, .paragraphStyle: style,
      ])
    if let wrap {
      style.lineBreakMode = .byWordWrapping
      let b = NSAttributedString(string: s, attributes: [.font: font(size, weight), .foregroundColor: color, .paragraphStyle: style])
      b.draw(with: NSRect(x: x, y: y - wrap, width: fit, height: wrap), options: [.usesLineFragmentOrigin])
      return
    }
    let area = a.size()
    let width = min(fit, ceil(area.width) + 1)
    a.draw(
      with: NSRect(x: x - width * align, y: y - area.height / 2, width: width, height: area.height),
      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
  }
  private func fill(_ r: NSRect, _ c: NSColor, _ radius: CGFloat = 10) {
    c.setFill()
    NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
  }

  private var backing: NSColor { ink.withAlphaComponent(strong ? 1 : 0.9) }
  private var soft: NSColor { strong ? ivory : muted }
  private var small: Bool { bounds.width < 1100 }
  private var edge: CGFloat { small ? 12 : 20 }
  private var safe: CGFloat { topInset ?? safeAreaInsets.top }
  private var base: CGFloat { small ? 12 : 20 }
  static func gap(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { hypot(a.x - b.x, a.y - b.y) }
  private var ended: Bool { command?.siege.winner != nil }
  private var steerable: Bool { !now.menu && !guiding && !ended }
  private var commanding: Bool { steerable && command != nil && !now.watching && council == nil }

  private func stir() {
    gestured = CACurrentMediaTime()
    input = gestured
    touched?()
    take()
  }
  private func take() {
    guard now.best == true else { return }
    act(.best(false))
    now.best = false
    if !calm, !UserDefaults.standard.bool(forKey: "tookView") {
      UserDefaults.standard.set(true, forKey: "tookView")
      speak(flight.held.isEmpty && cruise.held.isEmpty ? "Best view takes you back. W A S D also fly" : "Best view takes you back", CACurrentMediaTime(), 8)
    }
  }
  private var calming: Bool {
    get { memory.object(forKey: now.watching ? "calmWatch" : "calmView") as? Bool ?? (now.watching && !walks) }
    set { memory.set(newValue, forKey: now.watching ? "calmWatch" : "calmView") }
  }
  func toggleCalm() {
    guard steerable else { return }
    if calm { calming = false } else {
      calming = true
      command?.clear()
      pointed = nil
    }
    wake()
    needsDisplay = true
  }
  private func settle(_ time: Double) {
    let next = steerable && calming && command?.empty != false && !dragging && council == nil
    if next != calm {
      calm = next
      calmAt = time
      if calm {
        words = ""
        wordsUntil = 0
        pointed = nil
        trails = []
      }
      fade(chrome, calm || !shown ? 0 : 1, calm ? 0.33 : 0.12)
      fade(lone, calm && shown ? faint : 0, 0.33)
      calmChanged?(calm)
    }
    if veiled != calm {
      veiled = calm
      fade(world, calm ? 0 : 1, calm ? 0.33 : 0.12)
    }
  }
  private var faint: Float { strong ? 1 : 0.65 }
  func wake() {
    awake = CACurrentMediaTime()
    input = awake
    guard !shown else { return }
    shown = true
    if calm { fade(lone, faint, 0.12) } else { fade(chrome, 1, 0.12) }
  }
  func hide() {
    guard shown else { return }
    shown = false
    if command?.used == true { command?.clear() }
    pointed = nil
    focused = nil
    if calm { fade(lone, 0, 0.33) } else { fade(chrome, 0, 0.6) }
    if window?.isKeyWindow == true, bounds.contains(hover) { NSCursor.setHiddenUntilMouseMoves(true) }
  }
  private func fade(_ layer: CALayer, _ to: Float, _ time: Double) {
    let from = layer.presentation()?.opacity ?? layer.opacity
    layer.opacity = to
    let a = CABasicAnimation(keyPath: "opacity")
    a.fromValue = from
    a.duration = reduceMotion ? 0.12 : time
    layer.add(a, forKey: "fade")
  }

  private func adopt() {
    now = state()
    let siege = siege()
    if command?.siege !== siege {
      command = siege.map(Command.init)
      council = nil
      command?.at = { [weak self] id in self?.bodies.first { $0.id == id }.map { Site.Spot($0.x, $0.z) } }
      pointed = nil
      trails = []
      words = ""
      fieldView = nil
      queue = []
      greatAt = -100
      wordsUntil = 0
      changes = -1
    }
    bodies.removeAll(keepingCapacity: true)
    guard siege != nil else { return }
    for f in figures() where f.shown {
      bodies.append(Body(id: f.id, attacker: f.attacker, x: f.x, y: f.onWall == nil ? ground(f.x, f.z) : f.y, z: f.z))
    }
  }

  func refresh() {
    guard pose != nil, let layer else { return }
    let time = CACurrentMediaTime()
    pass += 1
    if chrome.superlayer == nil {
      world.zPosition = 1
      chrome.zPosition = 2
      lone.zPosition = 3
      lone.opacity = 0
      for l in [world, chrome, lone] {
        l.actions = ["opacity": NSNull(), "position": NSNull(), "bounds": NSNull(), "sublayers": NSNull()]
        layer.addSublayer(l)
      }
      awake = time
    }
    hemmed.removeAll(keepingCapacity: true)
    controls.removeAll(keepingCapacity: true)
    taken = Array(flags.values)
    flags.removeAll(keepingCapacity: true)
    hover = pointer ?? convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
    if rest.x < 0 { rest = hover }
    if time - gestured < 0.3 {
      rest = hover
    } else if hypot(hover.x - rest.x, hover.y - rest.y) >= (shown ? 2 : 8) {
      rest = hover
      wake()
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    adopt()
    if !ended { endedAt = nil } else if endedAt == nil {
      endedAt = time
      headed = false
    }
    let running = steerable && !now.paused && window?.occlusionState.contains(.visible) == true
    if running, keptAwake == nil {
      keptAwake = ProcessInfo.processInfo.beginActivity(options: .idleDisplaySleepDisabled, reason: "A night is running")
    } else if !running, let k = keptAwake {
      ProcessInfo.processInfo.endActivity(k)
      keptAwake = nil
    }
    settle(time)
    if steerable, flying || anchor != nil || command?.empty == false { touched?() }
    if !steerable || walks || stay && !calm { wake() }
    if guiding {
      guide()
    } else if now.menu || ended {
      menu()
    } else {
      play(time)
    }
    if shown, let id = focused, let c = controls.first(where: { $0.id == id }) {
      let r = c.rect
      plate("focus", r.insetBy(dx: -5, dy: -5), "\(r.size)", 60) {
        for (inset, color) in [(1.0, ink), (3, ivory)] {
          color.setStroke()
          let o = NSBezierPath(roundedRect: NSRect(origin: .zero, size: r.insetBy(dx: -5, dy: -5).size).insetBy(dx: inset, dy: inset), xRadius: 13, yRadius: 13)
          o.lineWidth = 2
          o.stroke()
        }
      }
    } else {
      focused = nil
    }
    trim(time)
    for p in plates.values where p.pass != pass && (shown || calm || p.superlayer !== chrome) { p.isHidden = true }
    for l in lines.values where l.pass != pass { l.isHidden = true }
    CATransaction.commit()
  }

  private func play(_ time: Double) {
    catchUp()
    asked = nil
    if let c = command {
      if !now.watching, !ended {
        let before = c.herald.shown?.id
        let told = c.herald.update(wills(c.siege), clock: c.siege.clock, most: memory.bool(forKey: "led") ? 16 : 8, quiet: calm)
        if let w = c.herald.shown, w.id != before { announce("\(c.name(w.wing)): \(w.words). \(w.yes), or \(w.no)") }
        if let w = told { queue.append(Command.Word(text: "\(c.name(w.wing)): \(w.words)", dim: true)) }
      }
      c.seen = { [weak self] p in self.map { h in h.lift(p.x, p.z).map(h.bounds.contains) ?? false } ?? true }
      c.update()
      if c.changes != changes {
        changes = c.changes
        input = time
        if c.empty { pointed = nil }
      }
      for w in c.take() {
        if !w.great {
          queue.insert(w, at: 0)
        } else if !clear(w.spot) {
          queue.append(w)
        }
      }
      if !flight.held.isEmpty || !cruise.held.isEmpty || now.paused || dragging { input = max(input, time) }
      if !c.empty, time - input > 60, !walks {
        c.clear()
        pointed = nil
        letGo = time
      }
    }
    if calm {
      for w in queue { announce(w.text) }
      queue = []
      if shown, time - awake > 2, anchor == nil, secondary == nil, !walks { hide() }
      let r = NSRect(x: bounds.maxX - edge - 104, y: bounds.maxY - safe - 16 - 44, width: 104, height: 44), near = r.contains(hover)
      plate("lone", r, "\(near)", 1, on: lone) { [unowned self] in
        fill(NSRect(origin: .zero, size: r.size), backing)
        if near { fill(NSRect(origin: .zero, size: r.size), ivory.withAlphaComponent(0.14)) }
        text("Calm view", 52, 22, 15, ivory, .semibold, align: 0.5)
        fill(NSRect(x: 52 - wide("Calm view", 15, .semibold) / 2, y: 6, width: wide("Calm view", 15, .semibold), height: 3), ivory, 1.5)
      }
      if time - calmAt >= 0.35 {
        control("calm", r, "Calm view, on") { [unowned self] in toggleCalm() }
        return
      }
    }
    if time >= wordsUntil, !calm, !now.watching, !now.paused, let w = queue.first {
      if !w.great || time - greatAt >= 120 {
        queue.removeFirst()
        if w.great { greatAt = time }
        speak(w.text, time)
        dimmed = w.dim
      }
      queue.removeAll { $0.great && !$0.keep }
    }
    if now.watching, !ended { queue = [] }
    let onBar = plates.contains { $0.key.hasPrefix("slab") && $0.value.pass >= pass - 1 && $0.value.frame.contains(hover) }
    let waiting = command.map { !$0.empty && !$0.used } ?? false
    if shown, !calm, time - awake > (onBar || waiting ? 10 : 3), !dragging, anchor == nil, secondary == nil, !walks, !stay {
      if command?.used == true { letGo = time }
      hide()
    }
    if council != nil {
      confer(time)
      return
    }
    if sight.blend > 0.02 { chart(Double(sight.blend)) }
    if commanding { field(time) }
    if !shown, now.paused || now.speed > 1 {
      let s = now.paused ? "Paused" : "Faster", w = wide(s, 15, .semibold) + 24
      plate("state", NSRect(x: bounds.maxX - edge - w, y: bounds.maxY - safe - 16 - 32, width: w, height: 32), s, 5, field: true) { [unowned self] in
        fill(NSRect(x: 0, y: 0, width: w, height: 32), backing)
        text(s, w / 2, 16, 15, ivory, .semibold, align: 0.5)
      }
    }
    if time < wordsUntil, !words.isEmpty {
      let s = words
      let w = min(bounds.width - 2 * edge, wide(s, 15, .semibold) + 36)
      let dim = dimmed
      plate("words", NSRect(x: bounds.midX - w / 2, y: base + 44 + 8 + 60 + 12, width: w, height: 40), "\(s)\(dim)", 6, field: true) { [unowned self] in
        fill(NSRect(x: 0, y: 0, width: w, height: 40), backing)
        text(s, w / 2, 20, 15, dim ? soft : ivory, dim ? .medium : .semibold, align: 0.5, fit: w - 24)
      }
    }
    top()
    bottom()
    point()
    if commanding { ask() }
  }
  private func clear(_ p: Site.Spot?) -> Bool {
    guard let p, let at = lift(p.x, p.z, 2), bounds.insetBy(dx: 60, dy: 60).contains(at), sight.blend < 0.5 else { return false }
    let e = eyePoint()
    return hypot(e.x - p.x, e.z - p.z) < 90 && visible(p.x, ground(p.x, p.z) + 4, p.z)
  }
  private func speak(_ s: String, _ now: Double, _ long: Double = 5) {
    dimmed = false
    words = s
    wordsUntil = now + long
    announce(s)
  }
  private func announce(_ s: String) {
    NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: s, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
  }
  func visible(_ x: Double, _ y: Double, _ z: Double) -> Bool {
    let e = eyePoint(), d = SIMD3(x, y, z) - e
    for w in Site.walls {
      let sx = w.to.x - w.from.x, sz = w.to.z - w.from.z, den = d.x * sz - d.z * sx
      guard abs(den) > 1e-9 else { continue }
      let t = ((w.from.x - e.x) * sz - (w.from.z - e.z) * sx) / den, u = ((w.from.x - e.x) * d.z - (w.from.z - e.z) * d.x) / den
      guard t > 0, t < 0.97, u >= 0, u <= 1 else { continue }
      let q = e + d * t
      if q.y < ground(q.x, q.z) + w.height { return false }
    }
    var t = 0.1
    while t < 0.95 {
      let q = e + d * t
      if q.y < ground(q.x, q.z) - 0.5 { return false }
      t += 0.05
    }
    return true
  }

  private func control(_ id: String, _ r: NSRect, _ spoken: String, enabled: Bool = true, twice: (() -> Void)? = nil, _ run: @escaping () -> Void) {
    controls.append(Control(id: id, rect: r, spoken: spoken, enabled: enabled, twice: twice, run: run))
  }
  private func slab(_ id: String, _ r: NSRect) {
    plate("slab " + id, r, "", 10) { [unowned self] in fill(NSRect(origin: .zero, size: r.size), backing) }
  }
  private func button(
    _ id: String, _ r: NSRect, _ title: String, spoken: String? = nil, icon: String? = nil, flag: String? = nil, look: Look = .plain,
    twice: (() -> Void)? = nil, _ run: @escaping () -> Void
  ) {
    control(id, r, (spoken ?? title) + (look == .lit ? ", on" : look == .off ? ", not available" : ""), enabled: look != .off, twice: twice, run)
    let near = r.contains(hover) && !dragging && look != .off, down = pressed == id
    let side = side
    plate("button " + id, r, "\(title)\(icon ?? "")\(flag ?? "")\(near)\(down)\(look)\(side)", 12) { [unowned self] in
      let b = NSRect(origin: .zero, size: r.size)
      let tint = look == .on ? ink : look == .off ? muted : ivory
      if look == .on { fill(b, ivory) }
      if near || down { fill(b, (look == .on ? ink : ivory).withAlphaComponent(down ? 0.24 : look == .on ? 0.08 : 0.14)) }
      if look == .line {
        ivory.withAlphaComponent(strong ? 0.8 : 0.3).setStroke()
        NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10).stroke()
      }
      let w = title.isEmpty ? 0 : wide(title, 15, .semibold)
      let lead: CGFloat = icon != nil ? 16 : flag != nil ? 20 : 0
      var x = max(4, (b.width - w - lead - (lead > 0 && w > 0 ? 8 : 0)) / 2)
      if let icon {
        Mark.draw(icon, CGPoint(x: x + 8, y: b.midY), 16, tint)
      } else if let flag {
        Mark.flag(side, flag, CGPoint(x: x - 2, y: b.midY - 15))
      }
      if lead > 0 { x += lead + 8 }
      text(title, x, b.midY, 15, tint, .semibold, fit: b.width - x - 2)
      if look == .lit { fill(NSRect(x: x, y: 6, width: w, height: 3), ivory, 1.5) }
    }
  }

  private func top() {
    let y = bounds.maxY - safe - 16 - 44
    if let c = command, mapping || now.paused {
      let s = c.remaining < 60 ? "Dawn is here" : "Dawn in \(Int((c.remaining / 60).rounded())) min"
      let w = wide(s, 15, .semibold) + 32
      plate("dawn", NSRect(x: edge, y: y, width: w, height: 44), s, 10) { [unowned self] in
        fill(NSRect(x: 0, y: 0, width: w, height: 44), backing)
        text(s, 16, 22, 15, ivory, .semibold)
      }
    }
    let r = NSRect(x: bounds.maxX - edge - 392, y: y, width: 392, height: 44)
    slab("time", r)
    button("pause", NSRect(x: r.minX, y: y, width: 112, height: 44), now.paused ? "Resume" : "Pause", icon: now.paused ? "play" : "pause") { [unowned self] in
      act(.pause(!now.paused))
    }
    button("faster", NSRect(x: r.minX + 112, y: y, width: 88, height: 44), "Faster", look: now.speed > 1 ? .lit : .plain) { [unowned self] in
      act(.speed(now.speed > 1 ? 1 : 4))
    }
    button("menu", NSRect(x: r.minX + 200, y: y, width: 88, height: 44), "Menu") { [unowned self] in openMenu() }
    button("calm", NSRect(x: r.minX + 288, y: y, width: 104, height: 44), "Calm view") { [unowned self] in toggleCalm() }
  }

  private func device(_ wing: Siege.Wing) -> String {
    let n = wing.name.lowercased()
    return Mark.art[n] == nil ? "venn" : n
  }

  private func bottom() {
    let best = now.best != nil && (now.best == false || stay || walks)
    let right = NSRect(x: bounds.maxX - edge - (best ? 168 : 64), y: base, width: best ? 168 : 64, height: 44)
    slab("view", right)
    button("map", NSRect(x: right.minX, y: base, width: 64, height: 44), "Map", look: mapping ? .lit : .plain) { [unowned self] in toggleMap() }
    if best {
      button("best", NSRect(x: right.minX + 64, y: base, width: 104, height: 44), "Best view", look: now.best == true ? .off : .plain) { [unowned self] in act(.best(true)) }
    }
    guard let c = command, !now.watching else { return }
    let each: CGFloat = small ? 104 : 116
    let wings = c.wings.filter { !c.living($0.id).isEmpty }
    let full = each * 5, bar = NSRect(x: bounds.midX - each * CGFloat(wings.count + 1) / 2, y: base, width: each * CGFloat(wings.count + 1), height: 44)
    slab("bar", bar)
    for (i, w) in wings.enumerated() {
      let r = NSRect(x: bar.minX + CGFloat(i) * each, y: base, width: each, height: 44)
      button(
        "wing \(w.id)", r, w.name, spoken: "\(w.name)'s wing. \(Command.peoples[Siege.peoples[w.id].rawValue])", flag: device(w),
        look: c.whole(w.id) ? .lit : .plain,
        twice: { [unowned self] in if let m = c.middle(c.living(w.id)) { look(m.x, m.z) } }
      ) { [unowned self] in
        pointed = nil
        c.choose(wing: w.id, adding: NSEvent.modifierFlags.contains(.shift) && !c.engines && !flying)
      }
    }
    button("engines", NSRect(x: bar.maxX - each, y: base, width: each, height: 44), "Engines", icon: "engine", look: c.engines ? .lit : .plain) { [unowned self] in
      pointed = nil
      c.chooseEngines()
    }
    guard !c.empty else { return }
    let r = NSRect(x: bounds.midX - full / 2, y: base + 44 + 8, width: full, height: 60)
    slab("chosen", r)
    var x = r.maxX - 8
    if !c.engines {
      let able = c.retreat
      let title = able ? "Fall back" : "Nowhere left to go", w = wide(title, 15, .semibold) + 24
      x -= w
      button("back", NSRect(x: x, y: r.minY + 8, width: w, height: 44), title, look: able ? .plain : .off) { [unowned self] in
        pointed = nil
        c.fallBack()
        trail(c)
      }
    }
    let own = c.mine
    if let w = own.first {
      let wings = Set(c.chosen.compactMap { c.status($0)?.wing })
      let title = "Leave it to \(c.engines ? "the crews" : wings.count == 1 ? c.name(w.wing) : "them")", wide = wide(title, 15, .semibold) + 24
      x -= wide
      button("leave", NSRect(x: x, y: r.minY + 8, width: wide, height: 44), title) { c.leave() }
    }
    let (name, second) = c.heading
    let room = x - r.minX - 24
    plate("heading", NSRect(x: r.minX + 16, y: r.minY, width: room, height: 60), name + second, 12) { [unowned self] in
      text(name, 0, second.isEmpty ? 30 : 39, 15, ivory, .semibold, fit: room)
      text(second, 0, 19, 13, soft, .medium, fit: room)
    }
  }
  private var flying: Bool { !flight.held.isEmpty || !cruise.held.isEmpty || !parked.isEmpty }

  private func trail(_ c: Command) {
    let now = CACurrentMediaTime()
    for w in c.mine where !trails.contains(where: { $0.id == w.id }) { trails.append((w.id, "", now + 2)) }
  }
  private func anchorPoint(_ a: Aimed) -> CGPoint? { screen(a.x, a.y, a.z) }

  private func point() {
    guard let p = pointed, let c = command, !c.empty, let at = anchorPoint(p.aim) else { return }
    let o = p.offer, second = o.refusal ?? o.line
    let w = max(180, max(wide(o.title, 15, .semibold), wide(second, 13)) + 40), h: CGFloat = second.isEmpty ? 44 : 56
    var r: NSRect
    if let s = settled, s.view == sight, s.rect.width == w { r = s.rect } else {
      let low = base + 44 + 8 + 60 + 8, high = bounds.maxY - safe - 68
      let room = NSRect(x: edge, y: low, width: bounds.width - 2 * edge, height: high - low)
      let centre = CGPoint(x: min(room.maxX, max(room.minX, at.x)), y: min(room.maxY, max(room.minY, at.y)))
      let spots = [
        NSRect(x: centre.x - w / 2, y: centre.y + 38, width: w, height: h), NSRect(x: centre.x - w / 2, y: centre.y - 38 - h, width: w, height: h),
        NSRect(x: centre.x + 40, y: centre.y - h / 2, width: w, height: h), NSRect(x: centre.x - 40 - w, y: centre.y - h / 2, width: w, height: h),
      ].map { q in NSRect(x: min(room.maxX - w, max(room.minX, q.minX)).rounded(), y: min(room.maxY - h, max(room.minY, q.minY)).rounded(), width: w, height: h) }
      r = spots.first { !$0.insetBy(dx: -24, dy: -24).contains(centre) } ?? spots[0]
      settled = (sight, r)
    }
    control("send", r, "\(o.title). \(second)", enabled: o.enabled) { [unowned self] in send() }
    let near = r.contains(hover) && o.enabled, down = pressed == "send"
    plate("send", r, "\(o)\(near)\(down)", 20) { [unowned self] in
      let b = NSRect(origin: .zero, size: r.size)
      fill(b, o.enabled ? ivory : ink.withAlphaComponent(0.96))
      if near || down { fill(b, ink.withAlphaComponent(down ? 0.24 : 0.08)) }
      text(o.title, b.midX, second.isEmpty ? 22 : 36, 15, o.enabled ? ink : muted, .semibold, align: 0.5)
      text(second, b.midX, 17, 13, o.enabled ? ink : ivory, .medium, align: 0.5)
    }
  }

  private func gather(_ i: Int) {
    let all = council?.schemes ?? Scheme.all(side)
    council = (all, i, CACurrentMediaTime(), ways(all[i]))
    announce(spokenPlan)
    needsDisplay = true
  }
  private func ways(_ s: Scheme) -> [[SIMD3<Double>]] {
    guard let c = command else { return [] }
    return s.parts.map { p in
      guard let plan = c.way(p) else { return [] }
      let from = plan.from, way = plan.route
      var out = [SIMD3<Double>](), last = from
      for q in way {
        let n = max(1, Int(Command.gap(last, q) / 2.5))
        for k in 0..<n {
          let t = Double(k) / Double(n), x = last.x + (q.x - last.x) * t, z = last.z + (q.z - last.z) * t
          out.append(SIMD3(x, ground(x, z) + 0.4, z))
        }
        last = q
      }
      out.append(SIMD3(last.x, 0, last.z))
      for _ in 0..<5 where out.count > 2 {
        let old = out
        for i in 1..<old.count - 1 {
          let near = old[max(0, i - 2)...min(old.count - 1, i + 2)]
          out[i] = near.reduce(SIMD3<Double>(), +) / Double(near.count)
        }
      }
      return out.map { SIMD3($0.x, ground($0.x, $0.z) + 0.4, $0.z) }
    }
  }
  private var framed = CGSize.zero
  private func survey(_ all: [Scheme]) {
    framed = bounds.size
    eye.camera?.fieldOfView = Vista.wide
    let lines = all.flatMap(ways)
    let goals = lines.compactMap(\.last).map { Site.Spot($0.x, $0.z) }
    guard !goals.isEmpty else { return }
    let mid = Site.Spot(goals.reduce(0) { $0 + $1.x } / Double(goals.count), goals.reduce(0) { $0 + $1.z } / Double(goals.count))
    var starts = [Site.Spot]()
    for s in lines.compactMap(\.first).map({ Site.Spot($0.x, $0.z) }) where !starts.contains(s) { starts.append(s) }
    starts.sort { Command.gap($0, mid) < Command.gap($1, mid) }
    let room = NSRect(x: edge + 40, y: base + 150, width: bounds.width - 2 * edge - 200, height: bounds.maxY - safe - 130 - (base + 150))
    let turn = side ? 0.0 : Double.pi
    while true {
      let points = goals + starts
      let west = points.map(\.x).min()!, east = points.map(\.x).max()!, north = points.map(\.z).min()!, south = points.map(\.z).max()!
      let x = (west + east) / 2
      for pitch in [1.05, 1.25, 1.42] {
        for distance in stride(from: 115.0, through: 280, by: 10) {
          for z in stride(from: north, through: south + 40, by: 7) {
            let at = side ? z : north + south - z
            move(CameraPose(x: x, z: at, rise: ground(x, at) + 2, angle: turn, pitch: pitch, distance: distance))
            if points.allSatisfy({ lift($0.x, $0.z).map(room.contains) ?? false }) { return }
          }
        }
      }
      if starts.isEmpty { break }
      starts.removeLast()
    }
    home()
  }
  private var spokenPlan: String {
    guard let k = council, let c = command else { return "" }
    let s = k.schemes[k.at]
    return "\(c.name(s.wing)) would do it this way. \(s.line) " + s.parts.map { "\(c.name($0.wing)): \($0.word), \(Command.place($0.intent.aim))." }.joined(separator: " ")
  }
  private func named(_ p: CGPoint) -> Aimed? {
    guard let a = picked(p, past: true).flatMap(aimed) else { return nil }
    if case .foe = a.thing { return nil }
    return a
  }
  private func revise(_ p: CGPoint) {
    guard let k = council, let c = command else { return }
    if case .company(let id)? = picked(p), let b = bodies.first(where: { $0.id == id }), b.attacker == side, let w = c.status(id)?.wing {
      balk = ""
      c.pick(w)
      return
    }
    guard !c.empty, let a = named(p) else { return }
    guard let part = c.part(a), let i = k.schemes[k.at].parts.firstIndex(where: { $0.wing == part.wing }) else {
      balk = c.denial(a)
      announce(balk)
      return
    }
    balk = ""
    council!.schemes[k.at].parts[i] = part
    council!.routes = ways(council!.schemes[k.at])
    council!.since = -1000
    c.clear()
    announce("\(c.name(part.wing)): \(part.word), \(Command.place(a))")
  }
  private func settleCouncil() {
    guard let k = council, let c = command else { return }
    council = nil
    balk = ""
    c.clear()
    let told = c.open(k.schemes[k.at])
    home()
    if !told { speak("One wing can't do its part and stays where it is", CACurrentMediaTime()) }
    act(.pause(false))
    wake()
    needsDisplay = true
  }
  private func confer(_ time: Double) {
    guard let k = council, let c = command else { return }
    wake()
    if framed != bounds.size, window?.inLiveResize != true { survey(Scheme.all(side)) }
    let s = k.schemes[k.at], side = self.side
    var used = [NSRect]()
    let low = base + 128, high = bounds.maxY - safe - 68
    for (i, p) in s.parts.enumerated() {
      let done = reduceMotion ? 1 : min(1, max(0, (time - k.since - Double(i) * 0.5) / 0.5))
      let all = k.routes[i]
      guard done > 0, all.count > 1 else { continue }
      let path = CGMutablePath()
      var pen = false
      for q in all.prefix(max(2, Int((Double(all.count) * done).rounded(.up)))) {
        guard let at = screen(q.x, q.y, q.z), bounds.insetBy(dx: -400, dy: -400).contains(at) else {
          pen = false
          continue
        }
        if pen { path.addLine(to: at) } else { path.move(to: at) }
        pen = true
      }
      let on = c.picking == p.wing
      if !path.isEmpty {
        line("plan \(i) soft", path, ink.withAlphaComponent(strong ? 0.75 : 0.34), width: p.own ? 11 : 8, z: 2.9)
        line("plan \(i)", path, p.own ? ordered : ivory, width: p.own ? 3.4 : 2, z: 3, alpha: p.own || on || strong ? 1 : 0.7)
      }
      guard done >= 1, let w = c.wings.first(where: { $0.id == p.wing }), let goal = all.last else { continue }
      let end = screen(goal.x, goal.y, goal.z).flatMap { bounds.contains($0) ? $0 : nil }
        ?? away(Site.Spot(goal.x, goal.z), NSRect(x: edge, y: low, width: bounds.width - 2 * edge, height: high - low))
      let label = w.name + (c.coming(p.wing).map { $0.at < 45 ? "" : ", in \(Command.minutes($0.at))" } ?? "") + ": \(p.word)", long = wide(label, 13, .semibold) + 14, n = device(w)
      let foot = CGPoint(x: min(bounds.maxX - edge - 32 - long, max(edge, end.x)), y: min(high - 60, max(low, end.y)))
      var r = NSRect(x: foot.x, y: foot.y + 24, width: 28 + long, height: 31)
      for _ in 0..<6 {
        guard let hit = used.first(where: { $0.insetBy(dx: -4, dy: -3).intersects(r) }) else { break }
        r.origin.y = hit.maxY + 6
      }
      used.append(r)
      if abs(end.x - foot.x) < 1, abs(end.y - foot.y) < 1 { pole("plan \(i)", foot, r.maxY, 1) }
      plate("plan flag \(i)", NSRect(x: r.minX, y: r.minY, width: 24, height: 31), "\(n)\(side)", 7, field: true) { Mark.flag(side, n, .zero) }
      name("plan \(i)", label, CGPoint(x: r.minX + 28, y: r.midY), z: 7)
      if on { line("plan \(i) lit", CGPath(rect: CGRect(x: r.minX + 35, y: r.midY - 14, width: long - 14, height: 3), transform: nil), nil, fill: ivory, z: 7.5) }
      control("council wing \(p.wing)", NSRect(x: r.minX - 4, y: r.midY - 22, width: r.width + 8, height: 44), "\(label), \(Command.place(p.intent.aim))" + (on ? ", chosen" : "")) { [unowned self] in
        balk = ""
        c.pick(p.wing)
      }
    }
    if let a = named(hover), !dragging, c.empty == false, !controls.contains(where: { $0.rect.contains(hover) }), !covered(hover), let at = anchorPoint(a) {
      let ring = CGMutablePath()
      lay(ring, a, max(2.6, sight.distance * 0.035))
      if ring.isEmpty { ring.addEllipse(in: CGRect(x: at.x - 27, y: at.y - 27, width: 54, height: 54)) }
      line("plan ring", ring, ordered, width: 2, z: 5)
    }
    let chosen = c.picking.map(c.name)
    let title = s.parts.contains(where: \.own) ? "\(c.name(s.wing))'s way, with your changes" : "\(c.name(s.wing)) would do it this way"
    let under = !balk.isEmpty ? balk : chosen.map { "Click where \($0)'s wing should go" } ?? (memory.bool(forKey: "led") ? s.line : s.line + " Click a flag to change it.")
    let w = min(bounds.width - 2 * edge, max(440, wide(under, 15) + 48))
    let r = NSRect(x: bounds.midX - w / 2, y: base, width: w, height: 128)
    slab("council", r)
    plate("council words", NSRect(x: r.minX, y: r.minY + 60, width: w, height: 68), title + under, 11) { [unowned self] in
      text(title, w / 2, 45, 15, ivory, .semibold, align: 0.5)
      text(under, w / 2, 20, 15, soft, .medium, align: 0.5, fit: w - 32)
    }
    button("council begin", NSRect(x: bounds.midX - 144, y: r.minY + 12, width: 140, height: 44), "Begin", spoken: "Begin. " + spokenPlan, look: .on) { [unowned self] in settleCouncil() }
    button("council other", NSRect(x: bounds.midX + 4, y: r.minY + 12, width: 140, height: 44), "Another way", look: .line) { [unowned self] in
      command?.clear()
      balk = ""
      if let k = council { gather((k.at + 1) % k.schemes.count) }
    }
    button("menu", NSRect(x: bounds.maxX - edge - 88, y: bounds.maxY - safe - 60, width: 88, height: 44), "Menu", look: .line) { [unowned self] in openMenu() }
  }

  private func ask() {
    guard let c = command, let w = c.herald.shown else {
      perch = nil
      return
    }
    let who = c.name(w.wing), side = self.side, sign = c.wings.first { $0.id == w.wing }.map(device) ?? "rusk"
    let room = NSRect(x: edge, y: base + 44 + 8 + 60 + 8, width: bounds.width - 2 * edge, height: bounds.maxY - safe - 68 - (base + 120))
    let at = lift(w.place.x, w.place.z, 0.3)
    guard let at, room.contains(at) else {
      let p = away(w.place, room.insetBy(dx: 34, dy: 34))
      let label = wide(who, 13, .semibold) + 14, r = NSRect(x: min(room.maxX - 60 - label, max(room.minX, p.x - 22)), y: p.y - 22, width: 60 + label, height: 44)
      circlet(CGPoint(x: r.minX + 22, y: r.midY), 17, w, c.siege.clock)
      control("will look", r, "\(who): \(w.words). Look there") { [unowned self] in look(w.place.x, w.place.z) }
      let near = r.contains(hover) && !dragging
      plate("will edge", r, "\(who)\(sign)\(near)", 14, field: true) { [unowned self] in
        fill(NSRect(x: 42, y: 8, width: label + 18, height: 28), backing, 6)
        if near { fill(NSRect(x: 42, y: 8, width: label + 18, height: 28), ivory.withAlphaComponent(0.14), 6) }
        Mark.flag(side, sign, CGPoint(x: 10, y: 7))
        text(who, 50, 22, 13, ivory, .semibold)
      }
      asked = (w, false)
      return
    }
    let title = "\(who): \(w.words)", yes = max(88, wide(w.yes, 15, .semibold) + 32), no = max(88, wide(w.no, 15, .semibold) + 32)
    let width = min(room.width, max(yes + no + 24, wide(title, 15, .semibold) + 32)), size = CGSize(width: width, height: 96)
    let over = controls.first { $0.id == "send" }?.rect.insetBy(dx: -8, dy: -8)
    let spots = [CGPoint(x: -width / 2, y: 34), CGPoint(x: 34, y: -48), CGPoint(x: -34 - width, y: -48), CGPoint(x: -width / 2, y: -34 - 96)].map { o in
      NSRect(origin: CGPoint(x: min(room.maxX - width, max(room.minX, at.x + o.x)), y: min(room.maxY - 96, max(room.minY, at.y + o.y))), size: size)
    }
    let ring = CGRect(x: at.x - 24, y: at.y - 24, width: 48, height: 48)
    func free(_ i: Int) -> Bool { !spots[i].intersects(ring) && over.map(spots[i].intersects) != true }
    if perch?.id != w.id || !free(perch!.spot) {
      let open = spots.indices.filter(free)
      let best = open.min { a, b in flags.values.filter(spots[a].intersects).count < flags.values.filter(spots[b].intersects).count }
      perch = (w.id, best ?? 0)
    }
    let r = spots[perch!.spot]
    circlet(at, 17, w, c.siege.clock)
    let knot = NSRect(x: at.x - 22, y: at.y - 22, width: 44, height: 44), lit = knot.contains(hover) && !dragging
    plate("will knot", knot, "\(lit)", 14, field: true) { [unowned self] in
      fill(NSRect(x: 5, y: 5, width: 34, height: 34), backing, 17)
      Mark.draw("knot", CGPoint(x: 22, y: 22), lit ? 22 : 18, ivory, 1.75)
    }
    plate("will", r, "\(title)\(size)", 13, field: true) { [unowned self] in
      fill(NSRect(origin: .zero, size: size), backing)
      text(title, 16, 74, 15, ivory, .semibold, fit: width - 32)
    }
    control("will knot", knot, "\(w.yes), \(title)") { [unowned self] in answer(true) }
    var x = r.minX + 8
    for (id, s, w, first) in [("will yes", w.yes, yes, true), ("will no", w.no, no, false)] {
      let b = NSRect(x: x, y: r.minY + 8, width: w, height: 44), near = b.contains(hover) && !dragging, down = pressed == id
      x += w + 8
      control(id, b, "\(s). \(title)") { [unowned self] in answer(first) }
      plate(id, b, "\(s)\(near)\(down)\(first)", 14, field: true) { [unowned self] in
        let f = NSRect(origin: .zero, size: b.size)
        if near || down { fill(f, ivory.withAlphaComponent(down ? 0.24 : 0.14)) }
        if first {
          ivory.withAlphaComponent(0.8).setStroke()
          NSBezierPath(roundedRect: f.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10).stroke()
        }
        text(s, f.midX, f.midY, 15, ivory, .semibold, align: 0.5)
      }
    }
    asked = (w, true)
  }
  private func circlet(_ at: CGPoint, _ r: CGFloat, _ w: Will, _ clock: Double) {
    let part = min(1, max(0.001, (clock - w.formed) / max(1, w.acts - w.formed)))
    let whole = CGMutablePath(), done = CGMutablePath()
    whole.addEllipse(in: CGRect(x: at.x - r - 3, y: at.y - r - 3, width: 2 * r + 6, height: 2 * r + 6))
    done.addArc(center: at, radius: r + 3, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi * part, clockwise: true)
    line("will case", whole, ink.withAlphaComponent(0.75), width: 5, z: 12)
    line("will rest", whole, ivory.withAlphaComponent(strong ? 0.5 : 0.25), width: 2, z: 12.1)
    line("will ring", done, ivory, width: 2.5, z: 12.2)
  }
  private func away(_ p: Site.Spot, _ room: NSRect) -> CGPoint {
    let e = eyePoint(), q = SIMD3(p.x, ground(p.x, p.z), p.z) - e
    let right = SIMD3<Double>(eye.simdWorldRight), up = SIMD3<Double>(eye.simdWorldUp), front = SIMD3<Double>(eye.simdWorldFront)
    var x = (q * right).sum(), y = (q * up).sum()
    let deep = (q * front).sum()
    if deep > 0.1 {
      let k = Double(bounds.height) / 2 / tan(Double(eye.camera?.fieldOfView ?? 48) * .pi / 360) / deep
      x = x * k + Double(bounds.midX - room.midX)
      y = y * k + Double(bounds.midY - room.midY)
    } else {
      y = -abs(y)
    }
    if hypot(x, y) < 1 { y = -1 }
    let k = min(Double(room.width) / 2 / max(1e-6, abs(x)), Double(room.height) / 2 / max(1e-6, abs(y)))
    let t = deep > 0.1 ? min(1, k) : k
    return CGPoint(x: Double(room.midX) + x * t, y: Double(room.midY) + y * t)
  }
  private func answer(_ yes: Bool) {
    guard let c = command, let w = c.herald.shown else { return }
    let taken = reply(c.siege, w.id, yes)
    c.herald.close(yes, c.siege.clock)
    if !taken, !yes, c.siege.winner == nil { speak("\(c.name(w.wing)): Too late. We've already begun", CACurrentMediaTime()) }
    needsDisplay = true
  }

  func send() {
    guard let p = pointed, let c = command, p.offer.enabled else { return }
    if c.send(p.aim) {
      let now = CACurrentMediaTime()
      for w in c.mine where !trails.contains(where: { $0.id == w.id }) { trails.append((w.id, p.offer.title, now + 2)) }
    }
    pointed = nil
    wake()
  }

  private func cased(_ id: String, _ path: CGPath, _ color: NSColor = ivory, width: CGFloat = 2, dash: [NSNumber]? = nil, z: CGFloat, alpha: Double = 1) {
    line(id + " case", path, ink.withAlphaComponent(0.75), width: width + 3, z: z, alpha: alpha)
    line(id, path, color, width: width, dash: dash, z: z + 0.1, alpha: alpha)
  }
  private func stroke(_ path: CGMutablePath, _ all: [CGPoint?], close: Bool = false) {
    let list = all.compactMap { $0 }
    guard list.count == all.count, list.count > 1 else { return }
    path.addLines(between: list)
    if close { path.closeSubpath() }
  }
  private func circle(_ path: CGMutablePath, _ x: Double, _ z: Double, _ r: Double, high: Double? = nil) {
    stroke(
      path,
      (0..<40).map { i in
        let q = SIMD2(x + cos(Double(i) * .pi / 20) * r, z + sin(Double(i) * .pi / 20) * r)
        return high.map { screen(q.x, $0, q.y) } ?? lift(q.x, q.y, 0.2)
      }, close: true)
  }
  private func lay(_ path: CGMutablePath, _ a: Aimed, _ r: Double) {
    switch a.thing {
    case .section(let id): circle(path, a.x, a.z, min(r, 2.8), high: HUD.walk(id, ground))
    case .gate(let id): circle(path, a.x, a.z, max(r, Site.gates[id].width / 2 + 0.6))
    case .building(let id): circle(path, a.x, a.z, max(r, hypot(Site.buildings[id].width, Site.buildings[id].depth) / 2 + 0.6))
    case .foe: circle(path, a.x, a.z, max(r, 4.4))
    case .ground, .keep: circle(path, a.x, a.z, r)
    }
  }
  static func walk(_ section: Int, _ ground: (Double, Double) -> Double) -> Double {
    let s = Siege.sections[section], foot = Siege.off(s.at, s.wall, 4)
    return ground(foot.x, foot.z) + Site.walls[s.wall].height + 0.2
  }

  private func trim(_ time: Double) {
    if hem.node.parent == nil {
      var root = eye
      while let up = root.parent { root = up }
      root.addChildNode(hem.node)
    }
    guard commanding, !calm, !hemmed.isEmpty else { return hem.clear(at: commanding && !calm ? time : nil) }
    let began = CACurrentMediaTime()
    if time - hemAt >= 0.25 || hemmed != hem.ids {
      hemAt = time
      var men = [Int: [SIMD3<Float>]](), mask: UInt32 = 0
      for b in bodies where b.attacker == side && hemmed.contains(b.id) {
        men[b.id] = []
        if b.id < 32 { mask |= 1 << UInt32(b.id) }
      }
      people?(mask) { id, at in men[id]?.append(at) }
      for b in bodies where men[b.id]?.isEmpty == true {
        men[b.id] = [(-3.6, -3.2), (3.6, -3.2), (3.6, 3.2), (-3.6, 3.2)].map { SIMD3(Float(b.x + $0.0), Float(b.y), Float(b.z + $0.1)) }
      }
      hem.gather(men, ids: hemmed) { [unowned self] x, z in Float(ground(Double(x), Double(z))) }
    }
    let unit = 2 * tan(Double(eye.camera?.fieldOfView ?? 48) * .pi / 360) / Double(max(1, bounds.height))
    hem.draw(time, eye: eye.simdWorldPosition, unit: Float(unit), strong: strong, still: reduceMotion, to: toWorld)
    hem.spent(CACurrentMediaTime() - began)
  }

  private func reached() -> Set<Int> {
    guard dragging, let r = band(), max(r.width, r.height) >= 44 else {
      if anchor != nil, case .company(let id, let wing) = first { return wing.map { Set(command?.living($0) ?? []) } ?? [id] }
      return []
    }
    var out = Set<Int>()
    for b in bodies where b.attacker == side {
      var inside = 0
      for i in -1...1 { for j in -1...1 { if let p = screen(b.x + Double(i) * 2.6, b.y + 0.9, b.z + Double(j) * 2.3), r.contains(p) { inside += 1 } } }
      if inside >= 5, mapping || visible(b.x, b.y + 1.6, b.z) { out.insert(b.id) }
    }
    return out
  }

  private func field(_ now: Double) {
    guard let c = command else { return }
    let lit = c.chosen.union(reached())
    let ring = CGMutablePath()
    hemmed = lit
    if c.engines {
      for e in c.picture.engines where e.health > 0 { circle(ring, e.at.x, e.at.z, 3.4) }
    }
    if !ring.isEmpty { cased("chosen", ring, width: 2, z: 3) }
    if dragging, let r = band() {
      let p = CGPath(roundedRect: r, cornerWidth: 3, cornerHeight: 3, transform: nil)
      line("band case", p, ink.withAlphaComponent(0.7), width: 4, z: 8)
      line("band", p, ivory, width: 1.5, fill: ivory.withAlphaComponent(0.07), z: 8.1)
    }
    if self.now.paused { for i in trails.indices { trails[i].until = now + 2 } }
    trails.removeAll { t in t.until < now || !c.wishes.contains { $0.id == t.id } }
    let path = CGMutablePath()
    var titled = Set<String>()
    var last = 0.0
    for t in trails {
      guard let w = c.wishes.first(where: { $0.id == t.id }), let to = anchorPoint(lifted(w.aim)) else { continue }
      last = max(last, t.until)
      let from = w.kind == .fire ? c.picture.engines.first { $0.health > 0 }?.at : c.middle(w.companies)
      if let from, let a = lift(from.x, from.z, 0.5) {
        path.move(to: a)
        path.addLine(to: to)
      }
      if !t.title.isEmpty, titled.insert(t.title).inserted {
        name("sent", t.title, CGPoint(x: to.x + 34, y: to.y), z: 9, alpha: Float(min(1, (t.until - now) * 2)))
      }
    }
    if !path.isEmpty { cased("trail", path, width: 2, dash: [7, 7], z: 4, alpha: min(1, (last - now) * 2)) }
    if var p = pointed, case .foe(let id) = p.aim.thing, let b = bodies.first(where: { $0.id == id }) {
      p.aim.x = b.x
      p.aim.y = b.y + 1
      p.aim.z = b.z
      pointed = p
    }
    if let p = pointed, let at = anchorPoint(p.aim) {
      let ring = CGMutablePath()
      lay(ring, p.aim, max(2.6, sight.distance * 0.035))
      if ring.isEmpty { ring.addEllipse(in: CGRect(x: at.x - 27, y: at.y - 27, width: 54, height: 54)) }
      if !ring.isEmpty { cased("target", ring, width: 2.5, z: 5) }
    }
    if shown { marks(c) }
  }
  private func lifted(_ a: Aimed) -> Aimed {
    var a = a
    a.y = max(a.y, ground(a.x, a.z) + 0.3)
    return a
  }

  private func pole(_ id: String, _ foot: CGPoint, _ top: CGFloat, _ alpha: Double) {
    let p = CGMutablePath()
    p.move(to: foot)
    p.addLine(to: CGPoint(x: foot.x, y: top))
    line("pole case " + id, p, ink.withAlphaComponent(0.7), width: 3, z: 6, alpha: alpha)
    line("pole " + id, p, ivory, width: 1.25, z: 6.1, alpha: alpha)
  }

  private func marks(_ c: Command) {
    let rings = CGMutablePath()
    var used = [NSRect]()
    for w in c.wishes where !trails.contains(where: { $0.id == w.id }) {
      guard let at = anchorPoint(lifted(w.aim)), bounds.contains(at) else { continue }
      let own = CGMutablePath()
      lay(own, w.aim, 2.6)
      rings.addPath(own)
      let e = eyePoint(), far = hypot(hypot(w.aim.x - e.x, w.aim.z - e.z), w.aim.y - e.y)
      let seen = mapping ? 1 : Vista.step(38, 50, far)
      guard seen > 0.02 else { continue }
      let n = c.wings.first { $0.id == w.wing }.map(device) ?? "rusk", side = self.side
      let foot = CGPoint(x: own.isEmpty ? at.x + 15 : own.boundingBox.maxX, y: own.isEmpty ? at.y : own.boundingBox.midY)
      let r = NSRect(x: foot.x, y: foot.y + 24, width: 24, height: 31)
      used.append(r)
      pole("wish \(w.id)", foot, r.maxY, seen)
      plate("wish \(w.id)", r, n, 7, field: true, alpha: Float(seen)) { Mark.flag(side, n, .zero) }
    }
    if !rings.isEmpty { cased("wishes", rings, width: 1.5, z: 2) }
    let e = eyePoint(), right = SIMD3<Double>(eye.simdWorldRight)
    let across = SIMD2(right.x, right.z) / max(0.01, hypot(right.x, right.z))
    for w in c.wings {
      guard let m = c.middle(c.living(w.id)), let id = c.living(w.id).min(by: { a, b in
        guard let p = c.spot(a), let q = c.spot(b) else { return false }
        return Command.gap(p, m) < Command.gap(q, m)
      }), let b = bodies.first(where: { $0.id == id }) else { continue }
      let d = SIMD3(b.x, b.y, b.z) - e, seen = mapping ? 1 : Vista.step(40, 55, (d * d).sum().squareRoot())
      let mates = bodies.filter { o in o.attacker == side && c.status(o.id)?.wing == w.id && hypot(o.x - b.x, o.z - b.z) < 24 }
      let out = 6.5 + (mates.map { ($0.x - b.x) * across.x + ($0.z - b.z) * across.y }.max() ?? 0)
      let at = SIMD2(b.x, b.z) + across * out
      guard seen > 0.02, let foot = mapping ? screen(b.x, b.y, b.z) : lift(at.x, at.y) else { continue }
      let label = wide(w.name, 13, .semibold) + 14
      var r = NSRect(x: foot.x, y: foot.y + 26, width: 28 + label, height: 31)
      for _ in 0..<6 {
        guard let hit = used.first(where: { $0.insetBy(dx: -4, dy: -2).intersects(r) }) else { break }
        r.origin.y = hit.maxY + 6
      }
      guard r.minY > base + 120, r.maxY < bounds.maxY - safe - 66, r.minX > 4, r.maxX < bounds.maxX - 4 else { continue }
      used.append(r)
      if seen > 0.5 { flags[w.id] = r }
      pole("\(w.id)", foot, r.maxY, seen)
      let side = self.side, n = device(w), on = c.whole(w.id)
      plate("flag \(w.id)", NSRect(x: r.minX, y: r.minY, width: 24, height: 31), n, 7, field: true, alpha: Float(seen)) { Mark.flag(side, n, .zero) }
      name("wing \(w.id)", w.name, CGPoint(x: r.minX + 28, y: r.midY), z: 7, alpha: Float(seen))
      if on, seen > 0.5 { line("lit \(w.id)", CGPath(rect: CGRect(x: r.minX + 35, y: r.midY - 14, width: label - 14, height: 3), transform: nil), nil, fill: ivory, z: 7.5) }
    }
    guard sight.blend > 0.5 else { return }
    for (i, s) in c.siege.sightings.enumerated() {
      guard let p = lift(s.at.x, s.at.z) else { continue }
      let size: CGFloat = s.ids.count > 5 ? 20 : s.ids.count > 1 ? 16 : 12
      let shape = Mark.foe(!side, CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size))
      let sure = s.age < 30
      line("foe case \(i)", shape, ink, width: 5, z: 5)
      line("foe \(i)", shape, ivory, width: 1.5, fill: (side ? Mark.tide : Mark.ember).withAlphaComponent(sure ? 1 : 0.35), z: 5.1)
      if s.age >= 60 { name("age \(i)", "\(Int(s.age / 60)) min ago", CGPoint(x: p.x + size / 2 + 3, y: p.y), z: 5, alpha: 0.9) }
    }
  }

  private func name(_ id: String, _ s: String, _ at: CGPoint, on: Bool = false, bare: Bool = false, z: CGFloat = 8, alpha: Float = 1) {
    let w = wide(s, 13, .semibold) + 14
    plate("name " + id, NSRect(x: at.x, y: at.y - 11, width: w, height: 22), "\(s)\(on)\(bare)", z, field: true, alpha: alpha) { [unowned self] in
      if !bare { fill(NSRect(x: 0, y: 0, width: w, height: 22), on ? ivory : ink.withAlphaComponent(strong ? 1 : 0.82), 5) }
      if bare {
        for (dx, dy) in [(-1.0, 0.0), (1, 0), (0, -1), (0, 1)] { text(s, 7 + dx, 11 + dy, 13, .black, .semibold) }
      }
      text(s, 7, 11, 13, on ? ink : ivory, .semibold)
    }
  }

  private func survey() -> [[(SIMD3<Double>, SIMD3<Double>)]] {
    if let contours { return contours }
    let step = 4.0
    let wide = Int((Site.east - Site.west) / step) + 1, deep = Int((Site.south - Site.north) / step) + 1
    let h = (0..<deep).map { j in (0..<wide).map { i in ground(Site.west + Double(i) * step, Site.north + Double(j) * step) } }
    var out = [[(SIMD3<Double>, SIMD3<Double>)]](repeating: [], count: 2)
    for j in 0..<deep - 1 {
      for i in 0..<wide - 1 {
        let x = Site.west + Double(i) * step, z = Site.north + Double(j) * step
        let c = [(x, z, h[j][i]), (x + step, z, h[j][i + 1]), (x + step, z + step, h[j + 1][i + 1]), (x, z + step, h[j + 1][i])]
        let low = c.map(\.2).min()!, high = c.map(\.2).max()!
        guard high - low < 40, high > 2.5 else { continue }
        var k = max(1, Int((low / 5).rounded(.up)))
        while Double(k) * 5 < high {
          let v = Double(k) * 5
          var hits = [SIMD3<Double>]()
          for e in 0..<4 {
            let a = c[e], b = c[(e + 1) % 4]
            if (a.2 > v) != (b.2 > v) {
              let t = (v - a.2) / (b.2 - a.2)
              hits.append(SIMD3(a.0 + (b.0 - a.0) * t, v, a.1 + (b.1 - a.1) * t))
            }
          }
          if hits.count >= 2 { out[k % 3 == 0 ? 1 : 0].append((hits[0], hits[1])) }
          if hits.count == 4 { out[k % 3 == 0 ? 1 : 0].append((hits[2], hits[3])) }
          k += 1
        }
      }
    }
    contours = out
    return out
  }

  private func chart(_ m: Double) {
    guard let known = command?.picture.known else { return }
    for (i, set) in survey().enumerated() {
      let path = CGMutablePath()
      for (a, b) in set {
        guard let p = screen(a.x, a.y, a.z), let q = screen(b.x, b.y, b.z), bounds.contains(p) || bounds.contains(q) else { continue }
        path.move(to: p)
        path.addLine(to: q)
      }
      line("height \(i)", path, ivory, width: 1, z: 0.5, alpha: (i == 0 ? 0.14 : 0.3) * m)
    }
    let outer = CGMutablePath(), inner = CGMutablePath(), shut = CGMutablePath(), open = CGMutablePath(), roads = CGMutablePath()
    for w in Site.walls {
      let a = SIMD2(w.from.x, w.from.z), d = HUD.along(w), size = HUD.gap(a, SIMD2(w.to.x, w.to.z))
      var holes = HUD.gateways.filter { $0.gate.ring == w.ring && Site.distance($0.gate.at, w.from, w.to) < 1.5 }.map { g -> (Double, Double) in
        let t = ((SIMD2(g.gate.at.x, g.gate.at.z) - a) * d).sum()
        return (t - g.gate.width / 2, t + g.gate.width / 2)
      }
      for b in Siege.sections where b.wall == w.id && known.sections[b.id] <= 0 {
        let t = ((SIMD2(b.at.x, b.at.z) - a) * d).sum()
        holes.append((t - 3.5, t + 3.5))
        let n = SIMD2(-d.y, d.x) * 2.2
        for k in [-1.0, 1] {
          let q = SIMD2(b.at.x, b.at.z) + d * (k * 3.5)
          stroke(open, [lift(q.x - n.x, q.y - n.y), lift(q.x + n.x, q.y + n.y)])
        }
      }
      var from = 0.0
      for h in holes.sorted(by: { $0.0 < $1.0 }) + [(size, size)] where h.0 > from {
        let p = a + d * from, q = a + d * h.0
        stroke(w.ring == .outer ? outer : inner, [lift(p.x, p.y), lift(q.x, q.y)])
        from = h.1
      }
    }
    for g in HUD.gateways {
      if g.gate.kind != .ramp && known.gates[g.gate.id] > 0 {
        if let p = lift(g.gate.at.x, g.gate.at.z) { shut.addEllipse(in: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)) }
      } else {
        let d = (g.b - g.a) / max(0.1, HUD.gap(g.a, g.b)), n = SIMD2(d.y, -d.x) * 2.6
        stroke(open, [lift(g.a.x, g.a.y), lift(g.a.x + n.x - d.x, g.a.y + n.y - d.y)])
        stroke(open, [lift(g.b.x, g.b.y), lift(g.b.x + n.x + d.x, g.b.y + n.y + d.y)])
      }
    }
    let steep = CGMutablePath()
    for p in Site.paths where !Site.zones[p.from].inside || !Site.zones[p.to].inside {
      let a = Site.zones[p.from].at, b = Site.zones[p.to].at
      let line = (0...10).map { k in lift(a.x + (b.x - a.x) * Double(k) / 10, a.z + (b.z - a.z) * Double(k) / 10) }
      if p.pace > 0.35 { if p.gate == nil && p.pace < 1 || p.from == 0 { stroke(roads, line) } } else { stroke(steep, line) }
    }
    cased("chart inner", inner, width: 2.5, z: 1, alpha: 0.8 * m)
    cased("chart wall", outer, width: 5, z: 1.2, alpha: m)
    line("chart gate case", shut, ink, width: 6, z: 1.4, alpha: m)
    line("chart gates", shut, ivory, width: 2.5, fill: ink, z: 1.5, alpha: m)
    let homes = CGMutablePath()
    for b in Site.buildings {
      guard let p = lift(b.at.x, b.at.z) else { continue }
      homes.move(to: CGPoint(x: p.x - 6, y: p.y - 6))
      for q in [(-6.0, 2.0), (0, 8), (6, 2), (6, -6)] { homes.addLine(to: CGPoint(x: p.x + q.0, y: p.y + q.1)) }
      homes.closeSubpath()
    }
    line("chart homes case", homes, ink, width: 5, z: 1.4, alpha: m)
    line("chart homes", homes, ivory, width: 1.75, fill: ink, z: 1.5, alpha: m)
    cased("chart open", open, amber, width: 3, z: 1.4, alpha: m)
    line("chart roads", roads, ivory, width: 2, dash: [1, 7], z: 0.8, alpha: 0.45 * m)
    line("chart steep", steep, ivory, width: 1.5, dash: [5, 5], z: 0.8, alpha: 0.45 * m)
    guard m > 0.5 else { return }
    var used = [NSRect]()
    func tag(_ id: String, _ t: String, _ x: Double, _ z: Double, _ bare: Bool) {
      guard let p = lift(x, z) else { return }
      let w = wide(t, 13, .semibold) + 14
      let r = NSRect(x: p.x - w / 2, y: p.y - 11, width: w, height: 22)
      guard bounds.insetBy(dx: 4, dy: 4).contains(r), !(used + taken).contains(where: { $0.intersects(r) }) else { return }
      used.append(r)
      name(id, t, CGPoint(x: r.minX, y: p.y), bare: bare, z: 2, alpha: Float(m) * 0.8)
    }
    for g in Site.gates where g.kind != .ramp && g.ring == .outer {
      let n = Siege.outward(Siege.gateWall[g.id])
      guard let p = lift(g.at.x, g.at.z), let q = lift(g.at.x + n.x, g.at.z + n.z) else { continue }
      let d = max(0.01, hypot(q.x - p.x, q.y - p.y)), w = wide(g.name, 13, .semibold) + 14
      let c = CGPoint(x: p.x + (q.x - p.x) / d * (w / 2 + 12), y: p.y + (q.y - p.y) / d * 24)
      let r = NSRect(x: c.x - w / 2, y: c.y - 11, width: w, height: 22)
      guard !(used + taken).contains(where: { $0.intersects(r) }) else { continue }
      used.append(r)
      name("gate \(g.id)", g.name, CGPoint(x: r.minX, y: c.y), z: 2, alpha: Float(m))
    }
    for z in Site.zones where !z.inside || [12, 14, 15, 17].contains(z.id) {
      tag("zone \(z.id)", z.name, z.at.x, z.at.z, true)
    }
  }


  private static func apart(_ a: CameraPose, _ b: CameraPose) -> Bool {
    abs(a.x - b.x) + abs(a.z - b.z) + abs(a.rise - b.rise) + abs(a.angle - b.angle) + abs(a.pitch - b.pitch) + abs(a.distance - b.distance) > 1e-6
  }
  private func catchUp() {
    let pose = pose()
    if let placed, !HUD.apart(pose, placed) { return }
    stopCamera()
    take(pose)
    sight.home = side ? 0 : .pi
    sight.blend = 0
    eye.camera?.fieldOfView = Vista.wide
    mapBlend?(0)
    cameraMoved?()
  }
  private func take(_ p: CameraPose) {
    sight.x = p.x
    sight.z = p.z
    sight.rise = p.rise
    sight.angle = p.angle
    sight.pitch = p.pitch
    sight.distance = p.distance
    placed = p
  }

  private func place() {
    let v = sight
    eye.camera?.fieldOfView = v.lens
    if v.blend <= 0 {
      move(CameraPose(x: v.x, z: v.z, rise: v.rise, angle: v.angle, pitch: v.pitch, distance: v.distance))
      take(pose())
    } else {
      let a = v.heading, tilt = v.tilt, reach = v.reach
      let x = v.x + sin(a) * reach * cos(tilt), z = v.z + cos(a) * reach * cos(tilt)
      eye.simdPosition = SIMD3(Float(x), Float(max(v.rise + reach * sin(tilt), floor(x, z))), Float(z))
      eye.simdOrientation =
        simd_quatf(angle: Float(a), axis: SIMD3(0, 1, 0)) * simd_quatf(angle: Float(-tilt), axis: SIMD3(1, 0, 0))
    }
    mapBlend?(v.blend)
    cameraMoved?()
  }

  private var scale: Double {
    2 * tan((eye.camera?.fieldOfView ?? CGFloat(Vista.wide)) * .pi / 360) / max(1, bounds.height)
  }
  func screen(_ x: Double, _ y: Double, _ z: Double) -> CGPoint? {
    let w = toWorld?(SIMD3(x, y, z)) ?? SIMD3(x, y, z)
    let v = eye.simdWorldTransform.inverse * SIMD4<Float>(Float(w.x), Float(w.y), Float(w.z), 1)
    guard v.z < -0.55 else { return nil }
    let k = -1 / (scale * Double(v.z))
    return CGPoint(x: bounds.midX + Double(v.x) * k, y: bounds.midY + Double(v.y) * k)
  }
  func ray(_ p: CGPoint) -> (from: SIMD3<Float>, along: SIMD3<Float>) {
    let t = eye.simdWorldTransform
    let d = t * SIMD4<Float>(Float((p.x - bounds.midX) * scale), Float((p.y - bounds.midY) * scale), -1, 0)
    return (SIMD3(t.columns.3.x, t.columns.3.y, t.columns.3.z), SIMD3(d.x, d.y, d.z))
  }
  func soil(_ p: CGPoint) -> SIMD2<Double>? {
    if let toBattle { return toBattle(p) }
    let r = ray(p)
    let from = SIMD3<Double>(r.from), along = SIMD3<Double>(r.along)
    let size = max(1e-9, (along * along).sum().squareRoot())
    let way = along / size
    var last = 0.0, t = 0.0
    let limit = way.y < -1e-3 ? min(1200, (from.y + 4) / -way.y) : 400
    func gap(_ t: Double) -> Double {
      let q = from + way * t
      return q.y - ground(q.x, q.z)
    }
    while t < limit {
      let g = gap(t)
      if g <= 0 {
        var a = last, b = t
        for _ in 0..<18 {
          let m = (a + b) / 2
          if gap(m) > 0 { a = m } else { b = m }
        }
        let q = from + way * b
        return SIMD2(q.x, q.z)
      }
      last = t
      t += max(0.25, g * (way.y < -0.7 ? 0.85 : 0.45))
    }
    guard way.y < -1e-3 else { return nil }
    let q = from + way * (from.y / -way.y)
    return SIMD2(q.x, q.z)
  }
  func lift(_ x: Double, _ z: Double, _ up: Double = 0) -> CGPoint? { screen(x, ground(x, z) + up, z) }
  private func firm(_ p: CGPoint) -> CGPoint {
    if let s = soil(p), hypot(s.x - sight.x, s.y - sight.z) < max(30, sight.distance * 1.4) { return p }
    return CGPoint(x: bounds.midX, y: bounds.midY)
  }
  private func hold(_ p: CGPoint, _ change: () -> Void) {
    let q = firm(p)
    let a = soil(q)
    change()
    place()
    if let a, let b = soil(q) {
      sight.x += a.x - b.x
      sight.z += a.y - b.y
      sight = sight.settled
      place()
    }
  }

  private func stopCamera() {
    glide = nil
    easing = nil
    if anchor == nil { clock?.invalidate() ; clock = nil }
  }
  private func run() {
    guard clock == nil, window != nil else { return }
    let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] t in
      guard let self else { return t.invalidate() }
      if !self.moveCamera() {
        t.invalidate()
        self.clock = nil
      }
    }
    clock = t
    RunLoop.main.add(t, forMode: .common)
  }
  func moveCamera() -> Bool {
    guard steerable else {
      glide = nil
      easing = nil
      return false
    }
    let now = CACurrentMediaTime()
    needsDisplay = true
    if let f = glide {
      let k = min(1, (now - f.began) / f.length)
      sight = f.from.toward(f.to, k)
      place()
      if k >= 1 { glide = nil }
      return k < 1
    }
    if let e = easing {
      let k = 1 - (now - e.began) / 0.12
      if k <= 0 {
        easing = nil
      } else {
        if rate.zoom != 0 { zoom(rate.zoom * k, e.at) }
        if rate.turn != 0 { turn(rate.turn * k, e.at) }
      }
      return true
    }
    if cruise.active && mapping {
      sail(1 / 60)
      return true
    }
    let rest = sight.settled
    if rest != sight {
      if now - slidAt > 0.06 {
        sight.x += (rest.x - sight.x) * 0.22
        sight.z += (rest.z - sight.z) * 0.22
        if hypot(rest.x - sight.x, rest.z - sight.z) < 0.05 { sight = rest }
        place()
      }
      return true
    }
    return false
  }
  private func sail(_ dt: Double) {
    let from = CameraPose(x: 0, z: 0, rise: 0, angle: sight.heading, pitch: 1.5, distance: min(90, sight.distance * 0.35))
    let to = cruise.update(from, dt: dt)
    let rise = to.rise - from.rise
    shift(to.x - from.x, to.z - from.z)
    if abs(rise) > 1e-6 { sight = sight.zoomed(-rise * 0.02, far: whole) }
    sight = sight.settled
    place()
    if sight.blend <= 0 {
      let keys = cruise.held
      cruise.stop()
      keys.forEach { flight.press($0) }
    }
  }
  private func shift(_ dx: Double, _ dz: Double) {
    let was = ground(sight.x, sight.z)
    if sight.blend > 0 {
      sight.slide(dx, dz)
    } else {
      sight.x += dx
      sight.z += dz
    }
    sight.rise += ground(sight.x, sight.z) - was
  }
  private func fly(_ to: Vista, _ length: Double) {
    stopCamera()
    flight.stop()
    cruise.stop()
    if reduceMotion || window == nil {
      if window != nil {
        let t = CATransition()
        t.type = .fade
        t.duration = 0.15
        layer?.add(t, forKey: "cut")
      }
      sight = to
      place()
    } else {
      glide = (sight, to, CACurrentMediaTime(), length)
      run()
    }
    needsDisplay = true
  }
  func look(_ x: Double, _ z: Double, turning: Bool = true) {
    var to = sight
    to.x = x
    to.z = z
    to.rise = ground(x, z) + 1.5
    if !mapping {
      to.blend = 0
      to.distance = min(max(24, sight.distance), 62)
      to.pitch = min(1.1, max(0.45, sight.pitch))
      if turning {
          var turns: [Double] = [0]
        for i in 1...12 { turns += [Double(i) * .pi / 12, Double(-i) * .pi / 12] }
        to.angle += turns.first { sees(x, z, to.angle + $0, to.pitch, to.distance) } ?? 0
      }
    }
    let far = hypot(x - sight.x, z - sight.z)
    let high = command?.empty ?? true ? 0.0 : 72
    let shift = Double(base + 44) / 2 + high / 2 - Double(safe + 76) / 2
    let unit: Double = 2 * tan(Vista.wide * .pi / 360) * to.distance / Double(max(1, bounds.height))
    let back: Double = shift * unit / max(0.35, sin(to.tilt)) * (1 - to.blend)
    to.x += sin(to.heading) * back
    to.z += cos(to.heading) * back
    fly(to.settled, far > 90 ? 1.2 : 0.9)
  }
  private func sees(_ x: Double, _ z: Double, _ angle: Double, _ pitch: Double, _ distance: Double) -> Bool {
    let from = SIMD3(x, ground(x, z) + 1.5, z), way = SIMD3(sin(angle) * cos(pitch), sin(pitch), cos(angle) * cos(pitch))
    var t = 6.0
    while t < distance {
      let q = from + way * t
      if q.y < floor(q.x, q.z) - 1 { return false }
      t += 2
    }
    return true
  }
  var mapping: Bool { glide != nil ? goingToMap : sight.blend > 0.5 }
  private var pads: (low: Double, high: Double) { (Double(base + 44) + 16, Double(safe) + 84) }
  private var whole: Double {
    let k = 2 * tan(Vista.wide * .pi / 360) / max(1, bounds.height)
    return max((Site.south - Site.north) / max(120, bounds.height - pads.low - pads.high), (Site.east - Site.west) / max(120, bounds.width - 40)) / k
  }
  func toggleMap() {
    guard council == nil else { return }
    let toMap = !mapping
    if glide == nil { if toMap { fieldView = sight } }
    var to: Vista
    if toMap {
      to = Vista(
        x: 0, z: (Site.north + Site.south) / 2 + (side ? 1 : -1) * (pads.low - pads.high) * tan(Vista.wide * .pi / 360) * whole / bounds.height,
        distance: whole, home: side ? 0 : .pi)
      to.angle = sight.angle
      to.pitch = sight.pitch
      to.rise = ground(to.x, to.z) + 2
      to.base = 110
      to.blend = 1
    } else {
      to = fieldView ?? Vista(x: sight.x, z: sight.z, angle: sight.angle, distance: 105, home: sight.home)
      if fieldView == nil { to.rise = ground(to.x, to.z) + 2 }
      to.blend = 0
    }
    goingToMap = toMap
    fly(to, 0.7)
  }
  func eyePoint() -> SIMD3<Double> { SIMD3<Double>(eye.simdWorldPosition) }
  private func grasp(_ p: CGPoint) -> SIMD3<Double> {
    let eye = eyePoint(), r = ray(p)
    let along = SIMD3<Double>(r.along)
    let way = along / max(1e-9, (along * along).sum().squareRoot())
    var best = max(4, sight.distance)
    var hit = false
    if let q = soil(p) {
      let d = SIMD3(q.x, ground(q.x, q.y), q.y) - eye
      let size = (d * d).sum().squareRoot()
      if size < 260 {
        best = size
        hit = true
      }
    }
    for w in Site.walls {
      let a = SIMD2(w.from.x, w.from.z), b = SIMD2(w.to.x, w.to.z)
      guard let o = slab(a, b, w.thickness, w.height), o.points.count > 2, o.distance(p) == 0, let q = face(a, b, w.thickness, w.height, p)
      else { continue }
      let d = q - eye
      let size = (d * d).sum().squareRoot()
      if size < best || !hit {
        best = size
        hit = true
      }
    }
    return eye + way * best
  }
  private func pan(_ dx: Double, _ dy: Double) {
    catchUp()
    let q = CGPoint(x: bounds.midX, y: bounds.midY - bounds.height * 0.1)
    let at = !dragging && bounds.contains(hover) ? hover : q
    var move: SIMD2<Double>?, grabbed: SIMD2<Double>?
    if let a = soil(at), let b = soil(CGPoint(x: at.x + dx, y: at.y + dy)), hypot(a.x - sight.x, a.y - sight.z) < max(30, sight.distance * 1.4) {
      move = a - b
      if hypot(a.x - b.x, a.y - b.y) <= sight.distance * 0.5 { grabbed = a }
    }
    let most = sight.distance * 0.5
    if move == nil || hypot(move!.x, move!.y) > most {
      let k = scale * sight.reach
      let right = -dx * k, ahead = -dy * k / max(0.4, abs(sin(sight.tilt)))
      let a = sight.heading
      move = SIMD2(cos(a) * right - sin(a) * ahead, -sin(a) * right - cos(a) * ahead)
    }
    shift(max(-most, min(most, move!.x)), max(-most, min(most, move!.y)))
    slidAt = CACurrentMediaTime()
    place()
    if sight.blend <= 0, let from = grabbed {
      for _ in 0..<2 {
        guard let b = soil(CGPoint(x: at.x + dx, y: at.y + dy)) else { break }
        let off = from - b
        guard hypot(off.x, off.y) < most * 0.5 else { break }
        sight.x += off.x
        sight.z += off.y
        place()
      }
    }
    needsDisplay = true
    if sight.settled != sight { run() }
  }
  private func zoom(_ amount: Double, _ p: CGPoint) {
    catchUp()
    needsDisplay = true
    if sight.blend > 0 {
      hold(p) { sight = sight.zoomed(amount, far: whole) }
      return
    }
    if amount < 0 {
      let next = sight.distance * exp(-amount)
      if next > 110 || pull > 0.35 {
        pull = 0
        fieldView = sight
        sight.home = sight.angle
        sight.base = min(240, max(sight.distance, 60))
        if sight.pitch > 0.05 { hold(p) { sight = sight.zoomed(amount, far: whole) } } else {
          sight = sight.zoomed(amount, far: whole)
          place()
        }
        goingToMap = true
        return
      }
    } else {
      pull = 0
    }
    let a = grasp(p), eye = eyePoint(), before = sight.distance
    let d = eye - a, size = max(0.01, (d * d).sum().squareRoot())
    let k = amount > 0 ? max(exp(-amount), min(1, 3 / size)) : exp(-amount)
    let to = a + d * k
    let reach = max(2.5, sight.distance * k)
    let from = SIMD3(sin(sight.angle) * cos(sight.pitch), sin(sight.pitch), cos(sight.angle) * cos(sight.pitch))
    let turn = to - from * reach
    sight.x = turn.x
    sight.rise = turn.y
    sight.z = turn.z
    sight.distance = reach
    place()
    if amount < 0 && sight.distance < before * exp(-amount) * 0.97 { pull -= amount } else { pull = 0 }
  }
  private func turn(_ by: Double, _ p: CGPoint) {
    catchUp()
    guard sight.blend <= 0 else { return }
    let a = grasp(p)
    let dx = sight.x - a.x, dz = sight.z - a.z
    let c = cos(-by), s = sin(-by)
    sight.x = a.x + dx * c + dz * s
    sight.z = a.z - dx * s + dz * c
    sight.angle -= by
    place()
    needsDisplay = true
  }
  private func look(turning dx: Double, _ dy: Double) {
    catchUp()
    if glide != nil || easing != nil { stopCamera() }
    move(flight.look(pose(), dx: dx, dy: dy))
    catchUp()
    needsDisplay = true
  }

  private func hull(_ all: [(Double, Double, Double)]) -> Outline? {
    let list = all.compactMap { screen($0.0, $0.1, $0.2) }
    return list.count == all.count ? Outline(list) : nil
  }
  func body(_ x: Double, _ z: Double, _ up: Double = 0) -> Outline? {
    let y = ground(x, z) + up
    var all = [(Double, Double, Double)]()
    for (dx, dz) in [(-3.6, -3.2), (3.6, -3.2), (3.6, 3.2), (-3.6, 3.2)] {
      all.append((x + dx, y, z + dz))
      all.append((x + dx, y + 2.2, z + dz))
    }
    return hull(all)
  }
  func slab(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ thick: Double, _ tall: Double) -> Outline? {
    let d = (b - a) / max(0.1, HUD.gap(a, b))
    let n = SIMD2(-d.y, d.x) * (thick / 2)
    let low = min(ground(a.x, a.y), ground(b.x, b.y))
    let high = max(ground(a.x, a.y), ground(b.x, b.y)) + tall
    var all = [(Double, Double, Double)]()
    for q in [a + n, a - n, b + n, b - n] {
      all.append((q.x, low, q.y))
      all.append((q.x, high, q.y))
    }
    return hull(all)
  }
  private static func along(_ w: Site.Wall) -> SIMD2<Double> {
    let d = SIMD2(w.to.x - w.from.x, w.to.z - w.from.z)
    return d / max(0.1, (d * d).sum().squareRoot())
  }
  static let gateways: [(gate: Site.Gate, a: SIMD2<Double>, b: SIMD2<Double>, thick: Double, tall: Double)] = Site.gates.map { g in
    let w = Site.walls.filter { $0.ring == g.ring }.min { Site.distance(g.at, $0.from, $0.to) < Site.distance(g.at, $1.from, $1.to) }!
    let d = along(w) * (g.width / 2), at = SIMD2(g.at.x, g.at.z)
    return (g, at - d, at + d, w.thickness + 1, w.height)
  }
  func house(_ b: Site.Building, _ tall: Double) -> Outline? {
    let c = cos(b.heading), s = sin(b.heading), y = ground(b.at.x, b.at.z)
    let corners: [(Double, Double)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
    var all = [(Double, Double, Double)]()
    for k in corners {
      let dx: Double = k.0 * b.width / 2, dz: Double = k.1 * b.depth / 2
      let px: Double = b.at.x + dx * c + dz * s, pz: Double = b.at.z - dx * s + dz * c
      all.append((px, y, pz))
      all.append((px, y + tall, pz))
    }
    return hull(all)
  }
  func face(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ thick: Double, _ tall: Double, _ p: CGPoint) -> SIMD3<Double>? {
    let r = ray(p)
    let from = SIMD3<Double>(r.from), way = SIMD3<Double>(r.along)
    let d = (b - a) / max(0.1, HUD.gap(a, b))
    var n = SIMD2(-d.y, d.x)
    if ((SIMD2(from.x, from.z) - a) * n).sum() < 0 { n = -n }
    let on = a + n * (thick / 2)
    let k = way.x * n.x + way.z * n.y
    guard abs(k) > 1e-6 else { return nil }
    let t = ((on.x - from.x) * n.x + (on.y - from.z) * n.y) / k
    guard t > 0 else { return nil }
    let q = from + way * t
    let s = min(HUD.gap(a, b), max(0, ((SIMD2(q.x, q.z) - a) * d).sum()))
    let spot = on + d * s
    let floor = ground(spot.x, spot.y)
    return SIMD3(spot.x, min(floor + tall, max(floor, q.y)), spot.y)
  }
  private func flagged(_ p: CGPoint) -> Int? { shown ? flags.first { $0.value.insetBy(dx: -4, dy: -7).contains(p) }?.key : nil }
  private func read(_ p: CGPoint) -> First {
    guard let c = command, !now.watching else { return .nothing }
    if let w = flagged(p), let id = c.living(w).first, c.chosen != Set(c.living(w)) { return .company(id, wing: w) }
    let top = picked(p), aim = picked(p, past: true).flatMap(aimed)
    var mine: Int?
    if case .company(let id)? = top, bodies.first(where: { $0.id == id })?.attacker == side { mine = id }
    var engine = false
    if case .engine? = picked(p, past: mine != nil) { engine = true }
    if case .engine? = top { engine = true }
    if c.empty {
      if let mine { return .company(mine, wing: nil) }
      if engine { return .engines }
      if case .building(let b)? = aim?.thing, c.picture.known.places[b].holder == side {
        let at = Site.buildings[b].at
        let inside = figures().first { $0.attacker == side && $0.inside == b } ?? figures().first { $0.attacker == side && hypot($0.x - at.x, $0.z - at.z) < 5 }
        if let inside { return .company(inside.id, wing: nil) }
      }
    } else if let mine, let b = bodies.first(where: { $0.id == mine }) {
      guard let aim, aim.thing != .ground, !c.chosen.contains(mine) || c.chosen.count > 0 else { return .company(mine, wing: nil) }
      let near: Bool
      switch aim.thing {
      case .section(let s):
        let w = Site.walls[Siege.sections[s].wall]
        near = Site.distance(Site.Spot(b.x, b.z), w.from, w.to) < 9
      default: near = hypot(aim.x - b.x, aim.z - b.z) < 13
      }
      return near ? .aim(aim) : .company(mine, wing: nil)
    }
    if engine, aim?.thing == .ground { return .engines }
    return aim.map(First.aim) ?? .nothing
  }

  private func hit(_ p: CGPoint) -> Control? { controls.last { $0.rect.contains(p) } }
  private func click(_ p: CGPoint, _ adding: Bool) {
    guard let c = command else { return }
    switch first {
    case .control, .nothing: break
    case .engines:
      pointed = nil
      c.chooseEngines()
    case .company(let id, let wing):
      let ids = wing.map(c.living) ?? [id]
      if adding, c.chosen.isSuperset(of: ids) { c.choose(Array(c.chosen.subtracting(ids))) } else if adding || c.chosen != Set(ids) {
        c.choose(ids, adding: adding)
      }
      pointed = nil
    case .aim(let aim):
      guard !c.empty, let offer = c.offer(aim) else { return }
      settled = nil
      pointed = (aim, offer)
      input = CACurrentMediaTime()
    }
  }
  private func covered(_ p: CGPoint) -> Bool {
    shown && plates.contains { $0.key.hasPrefix("slab") && !$0.value.isHidden && $0.value.pass == pass && $0.value.frame.contains(p) }
  }
  private func release() {
    anchor = nil
    anchorSoil = nil
    pressed = nil
    dragging = false
    if clock != nil && glide == nil {
      clock?.invalidate()
      clock = nil
      if sight.settled != sight { run() }
    }
  }
  private func band() -> NSRect? {
    guard let a = anchorSoil.flatMap({ lift($0.x, $0.y) }) ?? anchor else { return nil }
    let b = CGPoint(x: min(bounds.width, max(0, dragAt.x)), y: min(bounds.height, max(0, dragAt.y)))
    return NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
  }
  private func park() {
    parked = flight.held.union(cruise.held)
    flight.stop()
    cruise.stop()
  }
  private func unpark(_ e: NSEvent) {
    let keys = parked
    parked = []
    keys.forEach { press($0, again: true) }
    flight.fast = e.modifierFlags.contains(.shift) && !keys.isEmpty
  }

  override func mouseDown(with e: NSEvent) {
    let p = convert(e.locationInWindow, from: nil), again = e.clickCount >= 2
    rest = p
    focused = nil
    glideMuted = true
    needsDisplay = true
    touched?()
    if ended, !headed, !now.menu {
      if CACurrentMediaTime() - (endedAt ?? 0) >= 3 { headed = true }
      first = .nothing
      return
    }
    let asleep = !shown, button = hit(p)
    wake()
    if !steerable {
      if !again {
        pressed = button?.id
        first = .control(button?.id ?? "")
      }
      return
    }
    if glide != nil || easing != nil { stopCamera() }
    park()
    anchor = p
    dragAt = p
    if again {
      if case .control(let id) = first {
        pressed = button?.id == id && button?.twice != nil ? id : ""
      }
      return
    }
    if let button {
      first = .control(button.id)
      pressed = asleep && !button.id.hasPrefix("will") ? "" : button.id
      return
    }
    if covered(p) {
      first = .control("")
      pressed = ""
      return
    }
    anchorSoil = soil(p)
    first = read(p)
  }
  override func mouseDragged(with e: NSEvent) {
    guard steerable, let a = anchor, pressed == nil, commanding else { return }
    dragAt = convert(e.locationInWindow, from: nil)
    rest = dragAt
    wake()
    if !dragging, hypot(dragAt.x - a.x, dragAt.y - a.y) >= 5 {
      dragging = true
      run()
    }
    needsDisplay = true
  }
  override func mouseUp(with e: NSEvent) {
    let p = convert(e.locationInWindow, from: nil)
    let adding = e.modifierFlags.contains(.shift) && !flying
    defer {
      release()
      if steerable { unpark(e) }
      needsDisplay = true
    }
    if let id = pressed {
      guard let c = controls.first(where: { $0.id == id }), c.rect.contains(p), c.enabled else { return }
      if e.clickCount == 1 { c.run() } else if e.clickCount == 2 { c.twice?() }
      return
    }
    if council != nil, steerable, anchor != nil {
      if let a = anchor, e.clickCount == 1, hypot(p.x - a.x, p.y - a.y) < 8 { revise(p) }
      return
    }
    guard commanding, anchor != nil, let c = command else { return }
    if dragging, let r = band(), max(r.width, r.height) >= 44 {
      let ids = reached()
      pointed = nil
      if !ids.isEmpty { c.choose(Array(ids), adding: adding) } else if !adding { c.clear() }
      return
    }
    if e.clickCount == 1 { click(p, adding) } else if e.clickCount == 2, case .aim(let aim) = first {
      if pointed == nil { click(p, false) }
      if pointed?.aim.thing == aim.thing { send() }
    }
  }

  override func rightMouseDown(with e: NSEvent) {
    guard steerable, !sliding else { return }
    release()
    secondary = (convert(e.locationInWindow, from: nil), false)
  }
  override func rightMouseDragged(with e: NSEvent) {
    guard steerable, let s = secondary else { return }
    let p = convert(e.locationInWindow, from: nil)
    rest = p
    if !s.looked {
      guard hypot(p.x - s.at.x, p.y - s.at.y) >= 6 else { return }
      secondary = (s.at, true)
    }
    stir()
    if sight.blend > 0 { pan(e.deltaX, -e.deltaY) } else { look(turning: e.deltaX, e.deltaY) }
  }
  override func rightMouseUp(with e: NSEvent) { secondary = nil }

  private var gestures: Bool { steerable && anchor == nil }
  override func scrollWheel(with e: NSEvent) {
    let p = convert(e.locationInWindow, from: nil)
    guard gestures else { return }
    if e.phase.contains(.began) || e.phase.contains(.mayBegin) {
      glideMuted = false
      slid = 0
      sliding = true
      looking = e.modifierFlags.contains(.option)
    }
    if e.phase.contains(.ended) || e.phase.contains(.cancelled) { sliding = false }
    if !e.momentumPhase.isEmpty && glideMuted { return }
    if !e.phase.isEmpty, slid < 16 {
      slid += hypot(e.scrollingDeltaX, e.scrollingDeltaY)
      if slid < 16 {
        glideMuted = true
        return
      }
      glideMuted = false
    }
    stir()
    if glide != nil || easing != nil { stopCamera() }
    if !e.hasPreciseScrollingDeltas {
      zoom(max(-3, min(3, e.scrollingDeltaY)) * 0.09, p)
    } else if (e.phase.isEmpty && e.momentumPhase.isEmpty ? e.modifierFlags.contains(.option) : looking) && sight.blend <= 0 {
      guard e.momentumPhase.isEmpty else { return }
      let k = e.isDirectionInvertedFromDevice ? 1.0 : -1
      look(turning: e.scrollingDeltaX * k, e.scrollingDeltaY * k)
    } else if !twisting {
      hover = p
      pan(e.scrollingDeltaX, -e.scrollingDeltaY)
    }
  }
  override func magnify(with e: NSEvent) {
    guard gestures else { return }
    let p = convert(e.locationInWindow, from: nil)
    if e.phase.contains(.began) {
      pinched = 0
      pinching = false
      twisted = 0
      twisting = false
    }
    stir()
    if glide != nil || easing != nil { stopCamera() }
    if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
      if pinching { ease(p) }
      pinching = false
      pinched = 0
      return
    }
    if twisting && !pinching { return }
    pinched += e.magnification
    var step = Double(e.magnification)
    if !pinching {
      guard abs(pinched) >= 0.03 else { return }
      pinching = true
      step = pinched - (pinched < 0 ? -0.03 : 0.03)
    }
    rate = (step, 0)
    zoom(step, p)
  }
  override func rotate(with e: NSEvent) {
    let p = CGPoint(x: bounds.midX, y: bounds.midY)
    if e.phase.contains(.began) {
      twisted = 0
      twisting = false
    }
    if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
      if twisting, gestures, sight.blend <= 0.5 { ease(p) }
      twisting = false
      twisted = 0
      return
    }
    guard gestures, sight.blend <= 0.5 else { return }
    stir()
    twisted += Double(e.rotation)
    var step = Double(e.rotation)
    if !twisting {
      let need = pinching ? 20.0 : 12
      guard abs(twisted) >= need else { return }
      twisting = true
      step = twisted - (twisted < 0 ? -need : need)
    }
    if glide != nil || easing != nil { stopCamera() }
    let turn = step * .pi / 180
    rate = (0, turn)
    self.turn(turn, p)
  }
  private func ease(_ p: CGPoint) {
    guard !reduceMotion else { return }
    easing = (CACurrentMediaTime(), p)
    run()
  }

  private var walks: Bool { NSApp.isFullKeyboardAccessEnabled || NSWorkspace.shared.isVoiceOverEnabled }
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    if e.key == .undo, commanding {
      undo(nil)
      return true
    }
    return super.performKeyEquivalent(with: e)
  }
  @objc func undo(_ sender: Any?) {
    command?.undo()
    pointed = nil
    needsDisplay = true
  }
  override func keyDown(with e: NSEvent) {
    touched?()
    guard e.modifierFlags.intersection([.command, .option, .control]).isEmpty else {
      if !performKeyEquivalent(with: e) { super.keyDown(with: e) }
      return
    }
    if steerable, case .fly(let code)? = e.key {
      if !e.isARepeat { press(code) }
      return
    }
    guard !e.isARepeat else { return }
    needsDisplay = true
    input = CACurrentMediaTime()
    if ended, !headed, !now.menu {
      if input - (endedAt ?? 0) >= 3 { headed = true }
      return
    }
    switch e.key {
    case .back: cancelOperation(nil)
    case .accept:
      if let id = focused, let c = controls.first(where: { $0.id == id }) { if c.enabled { c.run() } } else if steerable { if council != nil { settleCouncil() } else if pointed != nil { send() } else if asked?.seen == true { answer(true) } } else if ended, !now.menu {
        if headed { openMenu() }
      } else if now.menu, !guiding {
        controls.first { $0.id == ways[min(mark, ways.count - 1)] }?.run()
      } else {
        controls.first { $0.id == "filled" }?.run()
      }
    case .fly(let code):
      guard now.menu, !guiding, !ways.isEmpty, let k = Keys.flight[code] else { return }
      if k == .left || k == (leading ? .back : .up) { mark = max(0, mark - 1) }
      if k == .right || k == (leading ? .forward : .down) { mark = min(ways.count - 1, mark + 1) }
    case .freeze:
      if let id = focused, let c = controls.first(where: { $0.id == id }) { if c.enabled { c.run() } } else if steerable { if council != nil { settleCouncil() } else { act(.pause(!now.paused)) } }
    case .calm: toggleCalm()
    case .wing(let n): summon(n)
    case .drawing:
      if walks { walk(e.modifierFlags.contains(.shift) ? -1 : 1) } else if steerable, !now.watching { toggleMap() }
    default: break
    }
  }
  private func summon(_ n: Int) {
    if council != nil, steerable, let c = command, c.wings.indices.contains(n) {
      balk = ""
      c.pick(c.wings[n].id)
      return
    }
    guard commanding, let c = command, c.wings.indices.contains(n) else { return }
    let w = c.wings[n].id
    guard !c.living(w).isEmpty else { return }
    if c.whole(w), c.chosen.count == c.living(w).count {
      if let m = c.middle(c.living(w)) { look(m.x, m.z) }
      return
    }
    pointed = nil
    c.choose(wing: w)
  }
  private func press(_ code: UInt16, again: Bool = false) {
    if !again && (anchor != nil || pressed != nil) {
      parked.insert(code)
      return
    }
    catchUp()
    needsDisplay = true
    defer { stir() }
    if mapping {
      if glide == nil { cruise.press(code) }
      run()
    } else {
      stopCamera()
      if sight.blend > 0 {
        sight.blend = 0
        place()
      }
      flight.press(code)
    }
  }
  override func keyUp(with e: NSEvent) {
    guard case .fly(let code)? = e.freed else { return }
    flight.release(code)
    cruise.release(code)
    parked.remove(code)
  }
  override func flagsChanged(with e: NSEvent) {
    let shift = e.modifierFlags.contains(.shift)
    if e.modifierFlags.contains(.command) {
      flight.stop()
      cruise.stop()
      parked = []
    }
    flight.fast = shift
    cruise.fast = shift
    super.flagsChanged(with: e)
  }
  func walk(_ by: Int) {
    let ids = controls.filter(\.enabled).map(\.id)
    guard !ids.isEmpty else { return }
    let at = focused.flatMap { ids.firstIndex(of: $0) }
    focused = ids[((at ?? (by > 0 ? -1 : 0)) + by + ids.count) % ids.count]
    needsDisplay = true
  }
  override func cancelOperation(_ sender: Any?) {
    needsDisplay = true
    if guiding {
      guiding = false
    } else if now.menu, leading {
      lead(false)
    } else if now.menu {
      if live { closeMenu() }
    } else if ended {
      return
    } else if dragging || anchor != nil {
      release()
    } else if pointed != nil {
      pointed = nil
    } else if command?.empty == false {
      command?.clear()
    } else if CACurrentMediaTime() - letGo > 2 {
      openMenu()
    }
  }

  private var live: Bool { now.resumable && !ended }
  func openMenu() {
    cruise.stop()
    release()
    stopCamera()
    parked = []
    pointed = nil
    command?.clear()
    kept = sight
    leading = false
    mark = 0
    act(.pause(true))
    eye.camera?.fieldOfView = Vista.wide
    mapBlend?(0)
    act(.menu(true))
    needsDisplay = true
  }
  private func closeMenu() {
    act(.menu(false))
    if let k = kept {
      sight = k
      place()
      placed = pose()
    }
    kept = nil
    act(.pause(council != nil))
    needsDisplay = true
  }
  func home() {
    flight.stop()
    cruise.stop()
    stopCamera()
    let z = side ? 24.0 : -8
    move(CameraPose(x: 0, z: z, rise: ground(0, z) + 2, angle: side ? 0 : .pi, pitch: 0.89, distance: 115))
  }
  func step(_ dt: Double) {
    if steerable, flight.active { move(flight.update(pose(), dt: min(dt, 0.05), floor: floor)) }
  }
  private func lead(_ on: Bool) {
    leading = on
    mark = on ? 0 : max(0, ways.firstIndex(of: "command") ?? 0)
    focused = nil
    needsDisplay = true
  }
  private func begin(_ side: Bool?, _ opening: Int) {
    kept = nil
    leading = false
    mark = 0
    act(.begin(attacker: side, beginning: opening))
    adopt()
    placed = nil
    home()
    if side != nil, command != nil {
      act(.pause(true))
      survey(Scheme.all(self.side))
      gather(0)
    } else {
      act(.pause(false))
    }
    wake()
    needsDisplay = true
  }

  private func ending() {
    let won = command?.siege.winner == side, time = CACurrentMediaTime() - (endedAt ?? 0)
    if time > (won ? 5 : 9) { headed = true }
    guard headed, let c = command else { return }
    if !now.watching, !memory.bool(forKey: "led") { memory.set(true, forKey: "led") }
    let gone = !c.siege.units.contains { $0.attacker && $0.hp > 0 }
    let title = side ? (won ? "The keep is yours" : gone ? "Your army has gone home" : "Dawn has come") : won ? "The Reach has held" : "The keep has fallen"
    let line = "About \(Int((Double(c.siege.survivors(side)) / 100).rounded()) * 100) still stand."
    let w: CGFloat = min(620, bounds.width - 40), r = NSRect(x: bounds.midX - w / 2, y: base + 20, width: w, height: 190)
    plate("sheet end", r, title + line, 1) { [unowned self] in
      fill(NSRect(origin: .zero, size: r.size), backing)
      text(title, w / 2, 144, 40, ivory, .regular, align: 0.5, serif: true)
      text(line, w / 2, 98, 15, ivory, .medium, align: 0.5)
    }
    button("menu", NSRect(x: bounds.midX - 60, y: r.minY + 20, width: 120, height: 44), "Menu", look: .line) { [unowned self] in openMenu() }
  }

  private func way(_ id: String, _ i: Int, _ title: String, _ size: CGFloat, _ r: NSRect, _ line: String, bare: Bool, _ run: @escaping () -> Void) {
    control(id, r, line.isEmpty ? title : "\(title). \(line)", run)
    if r.contains(hover), hypot(hover.x - pointedAt.x, hover.y - pointedAt.y) > 1 {
      pointedAt = hover
      mark = i
    }
    let on = mark == i, down = pressed == id
    plate("way " + id, r, "\(title)\(on)\(down)", 12) { [unowned self] in
      let q = NSRect(origin: .zero, size: r.size)
      if !bare { fill(q, backing) }
      if down { fill(q, ivory.withAlphaComponent(0.16)) }
      text(title, q.midX, q.midY + 2, size, ivory, .regular, align: 0.5, serif: true)
      if on { fill(NSRect(x: 16, y: 6, width: q.width - 32, height: 2), ivory, 1) }
    }
  }
  private func broad(_ s: String, _ size: CGFloat) -> CGFloat {
    ceil((s as NSString).size(withAttributes: [.font: font(size, .regular, serif: true)]).width) + 32
  }

  private func menu() {
    if ended, !now.menu { return ending() }
    let time = CACurrentMediaTime(), w = bounds.width, h = bounds.height
    if opened == nil { opened = live ? time - 9 : time }
    let dark = Float(max(0, min(1, 1 - (time - opened! - 1.5) / 0.8)))
    if dark > 0 {
      plate("dark", bounds, "", 80, alpha: dark) { [unowned self] in fill(NSRect(origin: .zero, size: bounds.size), ink, 0) }
      if dark == 1 { return }
    }
    let tall: CGFloat = 250
    plate("foot", NSRect(x: 0, y: 0, width: w, height: tall), "", 1) {
      NSGradient(
        colors: [ink.withAlphaComponent(0.96), ink.withAlphaComponent(0.88), ink.withAlphaComponent(0)], atLocations: [0, 0.62, 1], colorSpace: .sRGB)!
        .draw(in: NSRect(x: 0, y: 0, width: w, height: tall), angle: 90)
    }
    let line: String
    if leading {
      ways = ["attack", "defend"]
      mark = min(mark, 1)
      let size: CGFloat = small ? 28 : 34
      func stand(_ id: String, _ i: Int, _ title: String, _ x: Double, _ z: Double, _ up: Double, _ low: CGFloat, _ high: CGFloat, _ run: @escaping () -> Void) {
        let c = broad(title, size), at = lift(x, z, up) ?? CGPoint(x: w / 2, y: (low + high) / 2)
        let r = NSRect(x: min(w - 40 - c, max(40, at.x - c / 2)), y: min(high, max(low, at.y)), width: c, height: 56)
        way(id, i, title, size, r, "", bare: false, run)
      }
      let half = (h + tall) / 2
      stand("attack", 0, "Attack", 0, 46, 4, tall - 30, half - 70) { [unowned self] in begin(true, 0) }
      stand("defend", 1, "Defend", 0, -71, 34, half + 10, h - safe - 90) { [unowned self] in begin(false, 0) }
      line = mark == 0 ? "Take the keep before dawn." : "Hold the keep until dawn."
      button("back", NSRect(x: edge, y: base, width: 80, height: 44), "Back") { [unowned self] in lead(false) }
      let wide: CGFloat = 308
      for (i, s) in ["Easy", "Normal", "Hard"].enumerated() {
        button(
          s, NSRect(x: w / 2 - wide / 2 + CGFloat(i) * 104, y: base, width: 100, height: 44), s, spoken: "\(s) enemy",
          look: now.difficulty == i ? .lit : .plain
        ) { [unowned self] in act(.difficulty(i)) }
      }
    } else {
      var all: [(id: String, title: String, line: String, run: () -> Void)] = []
      if live, let c = command {
        let doing = now.watching ? "Watching" : side ? "Attacking" : "Defending"
        all.append(("continue", "Continue", "\(doing). Dawn in \(Int((c.remaining / 60).rounded())) min.", { [unowned self] in closeMenu() }))
      }
      all.append(("watch", "Watch", "The whole night, from both sides. Nothing to do.", { [unowned self] in begin(nil, 0) }))
      all.append(("command", "Command", "Lead one side. Your captains know their work.", { [unowned self] in lead(true) }))
      ways = all.map(\.id)
      mark = min(mark, all.count - 1)
      let size: CGFloat = small ? 34 : 42, gap: CGFloat = small ? 20 : 40
      let widths = all.map { broad($0.title, size) }
      var x = w / 2 - (widths.reduce(0, +) + gap * CGFloat(all.count - 1)) / 2
      for (i, one) in all.enumerated() {
        way(one.id, i, one.title, size, NSRect(x: x, y: base + 108, width: widths[i], height: 64), one.line, bare: true, one.run)
        x += widths[i] + gap
      }
      line = all[mark].line
      button("help", NSRect(x: edge, y: base, width: 132, height: 44), "How to play") { [unowned self] in guiding = true }
      button("quit", NSRect(x: w - edge - 80, y: base, width: 80, height: 44), "Quit") { [unowned self] in act(.quit) }
    }
    plate("way line", NSRect(x: w / 2 - 260, y: base + 68, width: 520, height: 32), line, 12) { [unowned self] in
      text(line, 260, 16, 15, ivory, .medium, align: 0.5)
    }
  }

  private func guide() {
    let w = min(620, bounds.width - 80)
    let r = NSRect(x: bounds.midX - w / 2, y: bounds.midY - 215, width: w, height: 430)
    plate("sheet guide", r, "", 1) { [unowned self] in
      fill(NSRect(origin: .zero, size: r.size), ink)
      text("How to play", 32, 386, 28, ivory, .regular, serif: true)
      text("Watch. Or choose some soldiers and double-click where they should go.", 32, 344, 15, ivory, .semibold, fit: w - 64)
      let rows = [
        ("Click or drag", "Choose soldiers"), ("Double-click", "Send them there"), ("Slide, pinch, twist", "Move the view"),
        ("W A S D, Q and E", "Fly. Shift is faster"), ("Option and slide", "Look around"), ("Space", "Pause"), ("1 to 4", "Choose a wing. Again goes there"),
      ]
      for (i, row) in rows.enumerated() {
        let y = 298 - CGFloat(i) * 34
        text(row.0, 32, y, 15, ivory, .semibold)
        text(row.1, 230, y, 15, soft, .medium)
      }
    }
    button("filled", NSRect(x: r.maxX - 32 - 110, y: r.minY + 24, width: 110, height: 44), "Done", look: .on) { [unowned self] in guiding = false }
  }

  override func isAccessibilityElement() -> Bool { false }
  override func accessibilityRole() -> NSAccessibility.Role? { .group }
  override func accessibilityLabel() -> String? { "Battle" }
  override func accessibilityChildren() -> [Any]? {
    guard pose != nil else { return [] }
    var list = [(id: String, label: String, rect: NSRect, enabled: Bool, press: (() -> Void)?)]()
    for c in controls { list.append((c.id, c.spoken, c.rect, c.enabled, c.run)) }
    if commanding, let c = command, !c.empty {
      let words = c.heading
      list.append(("heading", "\(words.0). \(words.1)", NSRect(x: bounds.midX - 300, y: base + 52, width: 200, height: 60), true, nil))
      var places = [Aimed]()
      for g in Site.gates where g.ring == .outer { places.append(Aimed(thing: .gate(g.id), x: g.at.x, y: ground(g.at.x, g.at.z) + 3, z: g.at.z)) }
      for b in Site.buildings { places.append(Aimed(thing: .building(b.id), x: b.at.x, y: ground(b.at.x, b.at.z) + 2, z: b.at.z)) }
      for z in Site.zones where z.id != Siege.keepZone { places.append(Aimed(thing: .ground, x: z.at.x, y: ground(z.at.x, z.at.z), z: z.at.z)) }
      if !c.engines { list.append(("hold", "Hold here", NSRect(x: bounds.midX, y: base + 60, width: 44, height: 44), true, { c.hold() })) }
      for (i, a) in places.enumerated() {
        let p = anchorPoint(a).flatMap { bounds.contains($0) ? $0 : nil } ?? CGPoint(x: bounds.midX, y: bounds.midY)
        list.append(("to \(i)", "Send to \(Command.place(a))", NSRect(x: p.x - 22, y: p.y - 22, width: 44, height: 44), true, { [unowned self] in
          guard let o = c.offer(a) else { return }
          pointed = (a, o)
          if o.enabled { send() } else { speak(o.refusal ?? "", CACurrentMediaTime()) }
        }))
      }
    }
    var kept = [String: SpokenControl]()
    let out = list.map { item -> SpokenControl in
      let e = spoken[item.id] ?? SpokenControl()
      e.setAccessibilityParent(self)
      e.setAccessibilityRole(item.press == nil ? .staticText : .button)
      e.setAccessibilityLabel(item.label)
      e.setAccessibilityEnabled(item.enabled)
      e.setAccessibilityFrameInParentSpace(item.rect)
      e.press = item.press.map { run in
        { [weak self] in
          run()
          self?.needsDisplay = true
        }
      }
      kept[item.id] = e
      return e
    }
    spoken = kept
    return out
  }
  override func accessibilityHitTest(_ point: NSPoint) -> Any? {
    guard let window else { return self }
    let p = convert(window.convertPoint(fromScreen: point), from: nil)
    return accessibilityChildren()?.last { ($0 as? SpokenControl)?.accessibilityFrameInParentSpace().contains(p) == true } ?? self
  }
}

final class Hem {
  static let slots = 12, ring = 64, strays = 24, small = 10
  struct Corner {
    var at = SIMD3<Float>()
    var color = SIMD4<Float>()
  }
  private struct Loop {
    var to: [SIMD3<Float>]
    var now: [SIMD3<Float>]
    var alpha: Float = 0
    var wanted = true
  }
  let node = SCNNode()
  private(set) var ids = Set<Int>()
  private(set) var outlines = [[SIMD3<Float>]]()
  private(set) var strayed = [SIMD3<Float>]()
  private(set) var cost = (total: 0.0, count: 0, worst: 0.0)
  private var loops = [Int: Loop]()
  private var buffer: MTLBuffer?
  private var before = 0.0
  private static let ways: [SIMD2<Float>] = (0..<ring).map { SIMD2(cos(Float($0) * 2 * .pi / Float(ring)), sin(Float($0) * 2 * .pi / Float(ring))) }
  private static let corners = slots * ring * 3 + strays * small * 3

  init() {
    node.isHidden = true
    node.castsShadow = false
    node.renderingOrder = 60
    let stride = MemoryLayout<Corner>.stride
    guard let b = MTLCreateSystemDefaultDevice()?.makeBuffer(length: Hem.corners * stride, options: .storageModeShared) else { return }
    memset(b.contents(), 0, b.length)
    buffer = b
    var index = [UInt16]()
    func band(_ from: Int, _ n: Int) {
      for i in 0..<n {
        let a = UInt16(from + i * 3), c = UInt16(from + (i + 1) % n * 3)
        for k: UInt16 in 0..<2 { index += [a + k, a + k + 1, c + k, c + k, a + k + 1, c + k + 1] }
      }
    }
    for s in 0..<Hem.slots { band(s * Hem.ring * 3, Hem.ring) }
    for s in 0..<Hem.strays { band(Hem.slots * Hem.ring * 3 + s * Hem.small * 3, Hem.small) }
    let g = SCNGeometry(
      sources: [
        SCNGeometrySource(buffer: b, vertexFormat: .float3, semantic: .vertex, vertexCount: Hem.corners, dataOffset: 0, dataStride: stride),
        SCNGeometrySource(buffer: b, vertexFormat: .float4, semantic: .color, vertexCount: Hem.corners, dataOffset: 16, dataStride: stride),
      ], elements: [SCNGeometryElement(indices: index, primitiveType: .triangles)])
    let m = SCNMaterial()
    m.lightingModel = .constant
    m.diffuse.contents = NSColor.white
    m.blendMode = .alpha
    m.isDoubleSided = true
    m.writesToDepthBuffer = false
    m.readsFromDepthBuffer = true
    g.materials = [m]
    node.geometry = g
    node.boundingBox = (SCNVector3(-400, -100, -400), SCNVector3(400, 300, 400))
  }

  func spent(_ t: Double) { cost = (cost.total + t, cost.count + 1, max(cost.worst, t)) }

  func clear(at time: Double?) {
    ids = []
    strayed = []
    guard !node.isHidden else { return }
    node.isHidden = true
    loops = [:]
    outlines = []
  }

  func gather(_ men: [Int: [SIMD3<Float>]], ids: Set<Int>, ground: (Float, Float) -> Float) {
    self.ids = ids
    strayed = []
    var groups = [(ids: [Int], at: SIMD2<Float>, men: [SIMD3<Float>])]()
    for (id, all) in men.sorted(by: { $0.key < $1.key }) where !all.isEmpty {
      let mid = all.reduce(SIMD3<Float>(), +) / Float(all.count)
      var bins = [Int](repeating: 0, count: 80)
      let far = all.map { hypot($0.x - mid.x, $0.z - mid.z) }
      for f in far { bins[min(79, Int(f))] += 1 }
      var sum = 0, edge = 79
      for (i, n) in bins.enumerated() {
        sum += n
        if sum * 5 >= all.count * 4 { edge = i + 1; break }
      }
      var body = [SIMD3<Float>]()
      body.reserveCapacity(all.count)
      for (p, f) in zip(all, far) { if f > Float(edge) + 12 { strayed.append(p) } else { body.append(p) } }
      let near = groups.indices.filter { i in groups[i].men.contains { hypot($0.x - mid.x, $0.z - mid.z) < Float(edge) + 6 } }
      var one = (ids: [id], at: SIMD2(mid.x, mid.z), men: body)
      for i in near.reversed() {
        one.ids += groups[i].ids
        one.men += groups[i].men
        groups.remove(at: i)
      }
      groups.append(one)
    }
    for k in loops.keys { loops[k]!.wanted = false }
    for g in groups.prefix(Hem.slots) {
      let key = g.ids.min()!, to = Hem.edge(g.men, ground)
      if var old = loops[key] {
        old.to = to
        old.wanted = true
        loops[key] = old
      } else { loops[key] = Loop(to: to, now: to) }
    }
  }

  static func edge(_ men: [SIMD3<Float>], _ ground: (Float, Float) -> Float) -> [SIMD3<Float>] {
    var hull = [SIMD3<Float>]()
    hull.reserveCapacity(ring)
    for u in ways {
      var best = -Float.infinity, at = SIMD3<Float>()
      for p in men {
        let d = p.x * u.x + p.z * u.y
        if d > best { best = d; at = p }
      }
      let up = at.y - ground(at.x, at.z)
      hull.append(SIMD3(at.x + u.x * 2.4, up > 1 ? up : 0, at.z + u.y * 2.4))
    }
    var along: [Float] = [0]
    for i in 0..<ring {
      let a = hull[i], b = hull[(i + 1) % ring]
      along.append(along[i] + hypot(b.x - a.x, b.z - a.z))
    }
    var even = [SIMD3<Float>](), k = 0
    even.reserveCapacity(ring)
    for i in 0..<ring {
      let want = along[ring] * Float(i) / Float(ring)
      while k < ring - 1, along[k + 1] < want { k += 1 }
      let t = (want - along[k]) / max(1e-4, along[k + 1] - along[k]), q = simd_mix(hull[k], hull[(k + 1) % ring], SIMD3(repeating: t))
      even.append(q)
    }
    for _ in 0..<6 {
      let old = even
      for i in 0..<ring { even[i] = (old[(i + ring - 1) % ring] + old[i] * 2 + old[(i + 1) % ring]) / 4 }
    }
    return even.map { SIMD3($0.x, ground($0.x, $0.z) + $0.y + 0.24, $0.z) }
  }

  func draw(_ time: Double, eye: SIMD3<Float>, unit: Float, strong: Bool, still: Bool, to world: ((SIMD3<Double>) -> SIMD3<Double>)?) {
    let dt = Float(min(0.2, max(0, time - before)))
    before = time
    let ease = still ? 1 : 1 - exp(-dt * 7), fade = still ? 1 : 1 - exp(-dt * 12)
    outlines.removeAll(keepingCapacity: true)
    for k in Array(loops.keys) {
      loops[k]!.alpha += ((loops[k]!.wanted ? 1 : 0) - loops[k]!.alpha) * fade
      if !loops[k]!.wanted, loops[k]!.alpha < 0.03 { loops[k] = nil; continue }
      for i in 0..<Hem.ring { loops[k]!.now[i] += (loops[k]!.to[i] - loops[k]!.now[i]) * ease }
    }
    guard let buffer else { return }
    let v = buffer.contents().bindMemory(to: Corner.self, capacity: Hem.corners)
    let ink = SIMD3<Float>(0.91, 0.86, 0.71)
    func band(_ from: Int, _ p: [SIMD3<Float>], _ alpha: Float) {
      let n = p.count
      for i in 0..<n {
        let a = p[(i + n - 1) % n], b = p[(i + 1) % n], q = p[i]
        var side = SIMD3<Float>(b.z - a.z, 0, a.x - b.x)
        side *= simd_length(eye - q) * unit * (strong ? 3.6 : 2.1) / max(1e-4, simd_length(side))
        for (k, (at, c)) in [(q - side, Float(0)), (q, alpha), (q + side, 0)].enumerated() {
          v[from + i * 3 + k] = Corner(at: world.map { SIMD3<Float>($0(SIMD3<Double>(at))) } ?? at, color: SIMD4(ink, c))
        }
      }
    }
    var slot = 0
    for (_, l) in loops.sorted(by: { $0.key < $1.key }) where slot < Hem.slots {
      band(slot * Hem.ring * 3, l.now, l.alpha * (strong ? 1 : 0.6))
      outlines.append(l.now)
      slot += 1
    }
    let none = Corner()
    for i in slot * Hem.ring * 3..<Hem.slots * Hem.ring * 3 { v[i] = none }
    let from = Hem.slots * Hem.ring * 3
    for s in 0..<Hem.strays {
      if s < strayed.count {
        let m = strayed[s]
        band(from + s * Hem.small * 3, (0..<Hem.small).map { i in
          let a = Float(i) * 2 * .pi / Float(Hem.small)
          return SIMD3(m.x + cos(a) * 0.55, m.y + 0.12, m.z + sin(a) * 0.55)
        }, strong ? 0.7 : 0.28)
      } else { for i in 0..<Hem.small * 3 { v[from + s * Hem.small * 3 + i] = none } }
    }
    node.isHidden = loops.isEmpty
  }
}
