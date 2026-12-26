import Foundation

enum Key: Equatable {
  case freeze, drawing, calm, back, accept, down, wing(Int), undo
  case fly(UInt16)
}

enum Keys {
  static let flight: [UInt16: Flight.Key] = [
    13: .forward, 126: .forward, 1: .back, 125: .back,
    0: .left, 123: .left, 2: .right, 124: .right,
    14: .up, 12: .down,
  ]
  static let plain: [UInt16: Key] = [
    49: .freeze, 48: .drawing, 4: .calm, 53: .back, 36: .accept, 76: .accept, 9: .down,
    18: .wing(0), 19: .wing(1), 20: .wing(2), 21: .wing(3),
  ]
  static let command: [UInt16: Key] = [6: .undo]
  static func read(_ code: UInt16, command held: Bool = false) -> Key? {
    held ? command[code] : flight[code] != nil ? .fly(code) : plain[code]
  }
}

#if canImport(AppKit)
  import AppKit
  extension NSEvent {
    var key: Key? {
      let held = modifierFlags.intersection([.command, .option, .control, .shift])
      if held.isDisjoint(with: [.command, .option, .control]) { return Keys.read(keyCode) }
      return held == .command ? Keys.read(keyCode, command: true) : nil
    }
    var freed: Key? { Keys.read(keyCode) }
  }
#endif
