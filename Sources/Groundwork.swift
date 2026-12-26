import SceneKit

enum Groundwork {
  enum Piece: Int, CaseIterable { case valley, sky, citadel, highlands }
  private static let gate = NSLock()
  private static var nodes = [Piece: SCNNode](), dome: SkyDome?

  static func lay() {
    let crew = DispatchGroup()
    for piece in Piece.allCases {
      DispatchQueue.global(qos: .userInitiated).async(group: crew) { Offstage.build { make(piece) } }
    }
    crew.wait()
  }

  private static func make(_ piece: Piece) {
    let made: SCNNode
    switch piece {
    case .valley: made = makeValley()
    case .citadel: made = makeCitadel()
    case .highlands: made = makeHighlands()
    case .sky:
      let ready = SkyDome(clouds: false)
      return gate.withLock { dome = ready }
    }
    gate.withLock { nodes[piece] = made }
  }

  static func node(_ piece: Piece) -> SCNNode? { gate.withLock { nodes.removeValue(forKey: piece) } }

  static func sky() -> SkyDome? {
    gate.withLock {
      defer { dome = nil }
      return dome
    }
  }
}
