import AppKit

let directory = URL(fileURLWithPath: "Art/Vesper.iconset")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
  for scale in 1...2 {
    let n = base * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let gold = NSColor(srgbRed: 1, green: 0.82, blue: 0.48, alpha: 1)
    let dark = NSColor(srgbRed: 0.025, green: 0.085, blue: 0.12, alpha: 1)
    let outer = NSBezierPath(
      roundedRect: NSRect(x: 65, y: 65, width: 894, height: 894), xRadius: 195, yRadius: 195)
    NSGradient(starting: dark, ending: NSColor(srgbRed: 0.035, green: 0.4, blue: 0.43, alpha: 1))!
      .draw(in: outer, angle: 80)
    gold.setStroke()
    outer.lineWidth = 14
    outer.stroke()
    gold.setFill()
    NSBezierPath(ovalIn: NSRect(x: 245, y: 247, width: 534, height: 534)).fill()
    func shape(_ points: [(Double, Double)], _ fill: NSColor) {
      let path = NSBezierPath()
      for (i, v) in points.enumerated() {
        if i == 0 {
          path.move(to: NSPoint(x: v.0, y: v.1))
        } else {
          path.line(to: NSPoint(x: v.0, y: v.1))
        }
      }
      path.close()
      fill.setFill()
      path.fill()
    }
    shape(
      [
        (161, 520), (324, 367), (385, 471), (512, 820), (640, 471), (700, 367), (863, 520),
        (512, 139),
      ], dark)
    shape([(175, 502), (512, 240), (849, 502), (512, 154)], gold)
    shape([(412, 450), (512, 677), (612, 450), (512, 325)], gold)
    shape([(482, 445), (512, 556), (542, 445), (512, 403)], dark)
    NSGraphicsContext.current = nil
    let suffix = scale == 2 ? "@2x" : ""
    try rep.representation(using: .png, properties: [:])!.write(
      to: directory.appendingPathComponent("icon_\(base)x\(base)\(suffix).png"))
  }
}
