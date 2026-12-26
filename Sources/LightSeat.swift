import SceneKit

enum LightSeat {
  static let moon = 0, flash = 1, casters = 2
  private static let turn = 3 * 7 * 13
  private static let name = Selector(("nodeRef"))

  static func seat(of node: SCNNode) -> Int? {
    guard node.responds(to: name), let ref = node.perform(name) else { return nil }
    let place = Int(UInt(bitPattern: ref.toOpaque()) % UInt(turn)), seat = place % 7
    return seat == place % 13 && (seat > 2 || seat == place % 3) ? seat : nil
  }

  static func node(_ seat: Int) -> SCNNode {
    precondition((0..<7).contains(seat))
    var passed = [SCNNode]()
    for _ in 0..<6000 {
      let node = SCNNode()
      if self.seat(of: node) == seat { return node }
      passed.append(node)
    }
    return SCNNode()
  }
}
