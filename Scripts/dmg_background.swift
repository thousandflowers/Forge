// Draws the picture behind the icons in the disk image: an arrow from Forge
// to Applications, and where to look if macOS will not open it.
//
//   swift Scripts/dmg_background.swift Resources/dmg
//
// Writes background.png and background@2x.png into the folder given.
// Scripts/dmg_layout.sh runs this and joins the two into the one TIFF the
// Finder wants; the positions here are the positions there.
import AppKit

let size = CGSize(width: 640, height: 400)
let app = CGPoint(x: 170, y: 160), applications = CGPoint(x: 470, y: 160)   // from the top left, as the Finder counts
let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")

// A mid grey, on purpose. The Finder writes the icons' names in black in
// light mode and in white in dark mode, over the same picture: on a light
// background the names disappear for half the people who open it.
let paper = NSColor(calibratedWhite: 0.49, alpha: 1)
let ink = NSColor(calibratedWhite: 0.10, alpha: 1)

func draw(scale: CGFloat) -> Data? {
  let pixels = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
  )!
  pixels.size = size
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
  paper.setFill()
  NSRect(origin: .zero, size: size).fill()

  // AppKit counts from the bottom; the Finder's positions count from the top.
  let y = size.height - app.y
  let from = CGPoint(x: app.x + 70, y: y), to = CGPoint(x: applications.x - 70, y: y)
  let arrow = NSBezierPath()
  arrow.move(to: from)
  arrow.line(to: to)
  arrow.move(to: CGPoint(x: to.x - 14, y: y + 11))
  arrow.line(to: to)
  arrow.line(to: CGPoint(x: to.x - 14, y: y - 11))
  arrow.lineWidth = 3
  arrow.lineCapStyle = .round
  arrow.lineJoinStyle = .round
  ink.setStroke()
  arrow.stroke()

  func write(_ text: String, size points: CGFloat, weight: NSFont.Weight, at top: CGFloat) {
    let line = NSAttributedString(string: text, attributes: [
      .font: NSFont.systemFont(ofSize: points, weight: weight), .foregroundColor: ink,
    ])
    let width = line.size().width
    line.draw(at: CGPoint(x: (size.width - width) / 2, y: size.height - top - line.size().height))
  }
  write("Drag Forge to Applications", size: 17, weight: .semibold, at: 34)
  write("macOS will stop the first launch. “Open Me First” says what to do.", size: 12, weight: .regular, at: 366)

  NSGraphicsContext.restoreGraphicsState()
  return pixels.representation(using: .png, properties: [:])
}

for (scale, name) in [(CGFloat(1), "background.png"), (2, "background@2x.png")] {
  guard let data = draw(scale: scale) else { fatalError("could not draw \(name)") }
  try data.write(to: folder.appendingPathComponent(name))
}
