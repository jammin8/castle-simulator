import Cocoa
import SceneKit
@testable import vesper

@MainActor
enum Veil {
  #if FOG
  static func picture(_ g: Game, _ path: String, _ caption: String) {
    let raw = g.field.snapshot(), w = 900.0, h = w * g.field.bounds.height / max(1, g.field.bounds.width)
    let map = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w), pixelsHigh: Int(h), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: map)
    raw.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
    (caption as NSString).draw(at: NSPoint(x: 10, y: 8), withAttributes: [.foregroundColor: NSColor.yellow, .font: NSFont.systemFont(ofSize: 17)])
    NSGraphicsContext.restoreGraphicsState()
    try? map.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
  }

  static func run() {
    Lab.launch(hidden: true) { @MainActor g in
      let folder = Stand.out, count = Int(Stand.number("count", 3))
      try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
      for side in [true, false] {
        let seed = UInt64(Stand.number("seed", 3)), minute = Stand.number("minute", 0.8), name = side ? "attack" : "defend"
        g.watching = false
        g.filming = false
        Stand.night(g, attacking: side, seed: seed, minute: minute)
        Sight.shared.begin(g.siege)
        await Lab.play(g, 4)
        let views = Sight.shared.views
        func truth() -> Stage { Stage(g.siege!) { Double(groundHeight(Float($0), Float($1))) } }
        let own = truth().figures.filter { $0.attacker == side && $0.hp > 0 && !$0.gone }
        let hidden = truth().figures.filter { $0.attacker != side && $0.hp > 0 && !$0.gone && $0.inside == nil && !views[$0.id].drawn }
          .sorted { a, b in own.map { hypot($0.x - a.x, $0.z - a.z) }.min() ?? 999 < own.map { hypot($0.x - b.x, $0.z - b.z) }.min() ?? 999 }
        say("\(name): fog on \(!Sight.shared.open), \(hidden.count) hidden companies outdoors")
        for f in hidden.prefix(count) {
          for open in [false, true] {
            g.watching = open
            let at = truth().figures[f.id]
            g.field.fly(CameraPose(x: at.x, z: at.z, rise: at.y - Double(groundHeight(Float(at.x), Float(at.z))) + 2, angle: 0.6, pitch: 0.35, distance: 34))
            await Lab.play(g, 2.2)
            let v = Sight.shared.views[f.id]
            let text = String(format: "%@ company %d, %@, clarity %.2f, drawn %@", name, f.id, open ? "everything shown" : "fog on", v.level, "\(v.drawn)")
            picture(g, "\(folder)/\(name)-\(f.id)-\(open ? "open" : "fog").png", text)
            say("  \(text)")
          }
        }
        g.watching = false
        g.field.fly(CameraPose(x: 0, z: 0, rise: 2, angle: side ? 0 : .pi, pitch: 0.5, distance: 170))
        await Lab.play(g, 2.5)
        picture(g, "\(folder)/\(name)-wide-fog.png", "\(name) wide, fog on")
        g.watching = true
        await Lab.play(g, 2.5)
        picture(g, "\(folder)/\(name)-wide-open.png", "\(name) wide, everything shown")
      }
    }
  }
  #else
  static func run() { say("this build has no fog wired in") }
  #endif
}
