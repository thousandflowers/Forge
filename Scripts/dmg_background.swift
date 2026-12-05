// Draws the picture behind the icons in the disk image: a sheet of blueprint
// paper with Forge and Applications in one dashed track, the way between them,
// and the three steps beside them.
//
//   swift Scripts/dmg_background.swift Resources/dmg
//
// Writes background.png and background@2x.png into the folder given.
// Scripts/dmg_layout.sh runs this and joins the two into the one TIFF the
// Finder wants; the positions here are the positions there.
import AppKit

let size = CGSize(width: 480, height: 600)
// Icon centres, from the top left, as the Finder counts.
let forge = CGPoint(x: 120, y: 150), applications = CGPoint(x: 120, y: 360), note = CGPoint(x: 120, y: 510)
let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")

// The Finder writes the icons' names in black in light mode and in white in
// dark mode, over the same picture: the paper is a blue both can be read on
// (black 5.0:1, white 4.2:1).
let paper = NSColor(srgbRed: 0.31, green: 0.49, blue: 0.75, alpha: 1)
let ink = NSColor(white: 1, alpha: 0.92), grid = NSColor(white: 1, alpha: 0.13)
let orange = NSColor(srgbRed: 1.0, green: 0.55, blue: 0.22, alpha: 1)
let steps = [
  ("TAKE FORGE", "Drag it down onto\nApplications."),
  ("DROP IT HERE", "Forge now lives in\nyour Applications folder."),
  ("OPEN IT ONCE", "macOS stops the first\nlaunch. This note says why."),
]

/// AppKit counts from the bottom; the Finder's positions count from the top.
func up(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: size.height - p.y) }

func stroke(_ from: CGPoint, _ to: CGPoint, _ width: CGFloat, _ color: NSColor) {
  let line = NSBezierPath()
  line.move(to: from)
  line.line(to: to)
  line.lineWidth = width
  color.setStroke()
  line.stroke()
}

func type(_ text: String, at point: CGPoint, size points: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = ink) {
  (text as NSString).draw(at: point, withAttributes: [
    .font: NSFont.monospacedSystemFont(ofSize: points, weight: weight), .foregroundColor: color,
  ])
}

/// macOS's own pointer, its tip at `tip`: somebody letting go of Forge.
func pointer(at tip: CGPoint) {
  let (x, y) = (tip.x, tip.y)
  let shape = NSBezierPath()
  for (dx, dy) in [(0.0, 0.0), (0, -26), (6.5, -19.5), (12, -30), (16.5, -28), (11, -17.5), (19.5, -17.5)] {
    let p = CGPoint(x: x + dx, y: y + dy)
    shape.elementCount == 0 ? shape.move(to: p) : shape.line(to: p)
  }
  shape.close()
  shape.lineJoinStyle = .round
  shape.lineWidth = 1.6
  NSColor.white.setFill()
  shape.fill()
  NSColor.black.setStroke()
  shape.stroke()
}

func drawSheet() {
  paper.setFill()
  NSRect(origin: .zero, size: size).fill()
  for x in stride(from: CGFloat(0), through: size.width, by: 20) {
    stroke(CGPoint(x: x, y: 0), CGPoint(x: x, y: size.height), x.truncatingRemainder(dividingBy: 100) == 0 ? 1 : 0.5, grid)
  }
  for y in stride(from: CGFloat(0), through: size.height, by: 20) {
    stroke(CGPoint(x: 0, y: y), CGPoint(x: size.width, y: y), y.truncatingRemainder(dividingBy: 100) == 0 ? 1 : 0.5, grid)
  }
  let border = NSBezierPath(rect: NSRect(x: 14, y: 14, width: size.width - 28, height: size.height - 28))
  border.lineWidth = 1.5
  ink.setStroke()
  border.stroke()
  // The title block.
  stroke(CGPoint(x: 14, y: size.height - 70), CGPoint(x: size.width - 14, y: size.height - 70), 1.5, ink)
  stroke(CGPoint(x: size.width - 110, y: size.height - 70), CGPoint(x: size.width - 110, y: size.height - 14), 1.5, ink)
  type("FORGE", at: CGPoint(x: 28, y: size.height - 48), size: 20, weight: .bold)
  type("INSTALLATION · 3 STEPS", at: CGPoint(x: 28, y: size.height - 63), size: 10, weight: .medium)
  type("FIG. 1", at: CGPoint(x: size.width - 96, y: size.height - 42), size: 12, weight: .semibold)
  type("macOS", at: CGPoint(x: size.width - 96, y: size.height - 60), size: 10)
}

/// Forge and Applications in one track: where it is, the way, where it goes.
func drawTrack() {
  let top = up(forge), bottom = up(applications)
  let track = NSRect(x: top.x - 68, y: bottom.y - 74, width: 136, height: (top.y + 52) - (bottom.y - 74))
  let shape = NSBezierPath(roundedRect: track, xRadius: 34, yRadius: 34)
  NSGraphicsContext.saveGraphicsState()
  shape.addClip()
  NSGradient(colors: [NSColor(white: 1, alpha: 0), NSColor(white: 1, alpha: 0), NSColor(white: 1, alpha: 0.18)],
             atLocations: [0, 0.45, 1], colorSpace: .sRGB)!.draw(in: track, angle: -90)
  NSGraphicsContext.restoreGraphicsState()
  shape.setLineDash([7, 5], count: 2, phase: 0)
  shape.lineWidth = 2
  orange.setStroke()
  shape.stroke()

  let from = top.y - 72, to = bottom.y + 52, dots = 7
  for i in 0..<dots {
    let t = CGFloat(i) / CGFloat(dots - 1), r = 1.8 + 2.6 * t, y = from - (from - to) * t
    orange.withAlphaComponent(0.35 + 0.65 * t).setFill()
    NSBezierPath(ovalIn: NSRect(x: top.x - r, y: y - r, width: 2 * r, height: 2 * r)).fill()
  }
  pointer(at: CGPoint(x: top.x + 4, y: to - 2))
}

func drawSteps() {
  let centred = NSMutableParagraphStyle()
  centred.alignment = .center
  for (i, icon) in [forge, applications, note].enumerated() {
    let y = up(icon).y, r: CGFloat = 19, x: CGFloat = 250
    let ring = NSBezierPath(ovalIn: NSRect(x: x - r, y: y + 6 - r, width: 2 * r, height: 2 * r))
    ring.lineWidth = 2.5
    orange.setStroke()
    ring.stroke()
    ("\(i + 1)" as NSString).draw(in: NSRect(x: x - r, y: y + 6 - 13, width: 2 * r, height: 26), withAttributes: [
      .font: NSFont.monospacedSystemFont(ofSize: 20, weight: .bold), .foregroundColor: orange, .paragraphStyle: centred,
    ])
    type(steps[i].0, at: CGPoint(x: 280, y: y + 10), size: 13, weight: .bold)
    type(steps[i].1, at: CGPoint(x: 280, y: y - 22), size: 10.5)
  }
}

func draw(scale: CGFloat) -> Data? {
  let pixels = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
  )!
  pixels.size = size
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
  drawSheet()
  drawTrack()
  drawSteps()
  NSGraphicsContext.restoreGraphicsState()
  return pixels.representation(using: .png, properties: [:])
}

for (scale, name) in [(CGFloat(1), "background.png"), (2, "background@2x.png")] {
  guard let data = draw(scale: scale) else { fatalError("could not draw \(name)") }
  try data.write(to: folder.appendingPathComponent(name))
}
