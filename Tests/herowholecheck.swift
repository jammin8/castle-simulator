import AppKit
import SceneKit

@main
struct HeroWholeCheck {
  static func main() {
    let root = SCNNode(), eye = SCNNode()
    eye.camera = SCNCamera(); eye.camera!.fieldOfView = 40
    let heroes = HeroView(root: root)
    heroes.ground = { _, _ in 0 }
    let soft = heroes.looks()[2].material.shaderModifiers![.surface]!
    var clock = 10.0, bad = 0
    for (name, far) in [("close", 6.0), ("middle", 18.0), ("far off", 80.0)] {
      heroes.reset()
      var dotted = 0, seen = 0
      for i in 0..<120 {
        clock += 1 / 60
        eye.position = SCNVector3(0, 1.2, far); eye.look(at: SCNVector3(0, 0.9, 0))
        heroes.lens(eye, width: 2560, height: 1600, wall: clock)
        for k in 0..<8 { heroes.pose(k, x: Double(k) * 0.8 - 2.8, y: 0, z: 0, heading: 1.57, acting: 0, actedAt: 0, hp: 1, moving: false, time: clock) }
        guard i > 60 else { continue }
        var one = false
        root.enumerateHierarchy { n, stop in
          if n.isHidden || n.parent?.isHidden == true || n.parent?.parent?.isHidden == true { return }
          guard let m = n.geometry?.firstMaterial, m.shaderModifiers?[.surface] != nil else { return }
          seen += 1
          if m.shaderModifiers?[.surface] == soft { one = true }
        }
        if one { dotted += 1 }
      }
      if dotted > 0 || seen == 0 { bad += 1 }
      print(dotted == 0 && seen > 0 ? "ok  " : "BAD ", "captains standing \(name): \(dotted) of 59 pictures drawn with the fading look, bodies seen \(seen / 59)")
    }
    print(bad == 0 ? "ALL GOOD" : "\(bad) BAD")
    exit(bad == 0 ? 0 : 1)
  }
}
