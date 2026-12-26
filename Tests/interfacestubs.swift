import Cocoa
import SceneKit

func valleyCameraHeight(x: Double, z: Double, focusX: Double = 0, focusZ: Double = 0) -> Double { 2 }
func groundHeight(_ x: Float, _ z: Float) -> Float { Float(Site.height(Double(x), Double(z))) }
func fortressClearance(x: Double, z: Double, margin: Double = 2.5) -> Double {
  Site.walls.filter { Site.distance(Site.Spot(x, z), $0.from, $0.to) < $0.thickness / 2 + margin }.map { Site.height(x, z) + $0.height + margin }.max() ?? 0
}

final class Field: NSView {
  let eye = SCNNode()
  var focusX = 0.0, focusZ = 4.0, angle = 0.32, pitch = 0.32, distance = 105.0
  var rise = 0.0
  private var lookBase: Double { min(2.0, 0.63 + distance * 0.035) }
  var pose: CameraPose {
    get { CameraPose(x: focusX, z: focusZ, rise: lookBase + rise, angle: angle, pitch: pitch, distance: distance) }
    set {
      focusX = newValue.x
      focusZ = newValue.z
      angle = newValue.angle
      pitch = newValue.pitch
      distance = newValue.distance
      rise = newValue.rise - lookBase
    }
  }
  func floor(_ x: Double, _ z: Double) -> Double { max(Double(groundHeight(Float(x), Float(z))) + 1.5, fortressClearance(x: x, z: z, margin: 0.8)) }
  func fly(_ next: CameraPose) {
    pose = Flight.settle(next, ground: { Double(groundHeight(Float($0), Float($1))) }, floor: floor)
    aim()
  }
  func aim() {
    pitch = min(1.5, max(-0.7, pitch))
    pose = Flight.bound(pose)
    let place = pose.eye
    eye.position = SCNVector3(place.x, max(place.y, floor(place.x, place.z)), place.z)
    eye.eulerAngles = SCNVector3Zero
    eye.look(at: SCNVector3(focusX, pose.rise, focusZ), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
  }
}
final class Game: NSObject {
  var window: NSWindow!
  var field: Field!
  var hud: HUD!
  let flight = Flight()
  var siege: Siege?
  var state = HUD.State()
  var side = true
  var figures = [Stage.Figure]()
  func wire() {
    hud.siege = { [unowned self] in siege }
    hud.figures = { [unowned self] in figures }
    hud.state = { [unowned self] in state }
    hud.pose = { [unowned self] in field.pose }
    hud.move = { [unowned self] in field.fly($0) }
    hud.floor = { [unowned self] in field.floor($0, $1) }
    hud.act = { [unowned self] a in
      switch a {
      case .pause(let p): state.paused = p
      case .speed(let v): state.speed = v
      case .difficulty(let d): state.difficulty = d
      case .menu(let m):
        state.menu = m
        state.resumable = true
      case .begin(let attacker, _):
        state.watching = attacker == nil
        start(attacker ?? true)
      case .best(let b): state.best = b
      case .quit: break
      }
    }
  }
  var best: Bool?
  func start(_ attacking: Bool) {
    side = attacking
    state.menu = false
    state.speed = 1
    var s = Siege.Start()
    s.attacker = side
    s.seed = 7
    s.options.orderDelay = 0
    siege = Siege(s)
    siege!.spectating = true
    mirror()
  }
  func mirror() { figures = Stage(siege!) { Double(groundHeight(Float($0), Float($1))) }.figures }
  func play(_ seconds: Double) {
    for i in 0..<Int(seconds * 60) {
      siege!.tick()
      if i % 30 == 0 {
        mirror()
        hud.refresh()
      }
    }
    mirror()
    hud.refresh()
  }
  func tick(_ seconds: Double) {
    for _ in 0..<Int(seconds * 60) where flight.active { hud.step(1 / 60) }
    hud.refresh()
  }
}
