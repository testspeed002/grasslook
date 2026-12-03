import AppKit
import CoreGraphics
import Foundation

private let canvasWidth: CGFloat = 640
private let canvasHeight: CGFloat = 400

private func color(_ hex: UInt32, alpha: CGFloat = 1.0) -> NSColor {
  let r = CGFloat((hex >> 16) & 0xFF) / 255.0
  let g = CGFloat((hex >> 8) & 0xFF) / 255.0
  let b = CGFloat(hex & 0xFF) / 255.0
  return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

private func rectFromTop(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> NSRect {
  NSRect(x: x, y: canvasHeight - y - height, width: width, height: height)
}

private func pointFromTop(x: CGFloat, y: CGFloat) -> NSPoint {
  NSPoint(x: x, y: canvasHeight - y)
}

private func drawCenteredText(
  _ text: String,
  centerYFromTop: CGFloat,
  font: NSFont,
  textColor: NSColor
) {
  let paragraph = NSMutableParagraphStyle()
  paragraph.alignment = .center
  let attrs: [NSAttributedString.Key: Any] = [
    .font: font,
    .foregroundColor: textColor,
    .paragraphStyle: paragraph,
  ]
  let attributed = NSAttributedString(string: text, attributes: attrs)
  let size = attributed.size()
  let drawRect = rectFromTop(
    x: 0,
    y: centerYFromTop - size.height / 2.0,
    width: canvasWidth,
    height: size.height + 4.0
  )
  attributed.draw(in: drawRect)
}

private func drawDropZone(centerX: CGFloat, topY: CGFloat, width: CGFloat = 160, height: CGFloat = 168) {
  let boxRect = rectFromTop(
    x: centerX - width / 2.0,
    y: topY,
    width: width,
    height: height
  )
  let path = NSBezierPath(roundedRect: boxRect, xRadius: 24, yRadius: 24)
  color(0xFFFFFF, alpha: 0.72).setFill()
  path.fill()

  path.lineWidth = 1.25
  color(0x2D6A4F, alpha: 0.22).setStroke()
  path.stroke()
}

private func drawArrow(startX: CGFloat, endX: CGFloat, centerY: CGFloat) {
  let y = canvasHeight - centerY
  let shaft = NSBezierPath()
  shaft.move(to: NSPoint(x: startX, y: y))
  shaft.line(to: NSPoint(x: endX - 2, y: y))
  shaft.lineWidth = 2.5
  shaft.lineCapStyle = .round
  color(0x2D6A4F, alpha: 0.90).setStroke()
  shaft.stroke()

  let head = NSBezierPath()
  head.move(to: NSPoint(x: endX - 10, y: y + 8))
  head.line(to: NSPoint(x: endX, y: y))
  head.line(to: NSPoint(x: endX - 10, y: y - 8))
  head.lineWidth = 2.5
  head.lineCapStyle = .round
  head.lineJoinStyle = .round
  color(0x2D6A4F, alpha: 0.90).setStroke()
  head.stroke()
}

private func renderBackground(scale: Int, outputPath: String) throws {
  let pixelsWide = Int(canvasWidth) * scale
  let pixelsHigh = Int(canvasHeight) * scale

  guard
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: pixelsWide,
      pixelsHigh: pixelsHigh,
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0,
      bitsPerPixel: 0
    )
  else {
    throw NSError(domain: "DmgBackground", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate bitmap"])
  }
  rep.size = NSSize(width: canvasWidth, height: canvasHeight)

  guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
    throw NSError(domain: "DmgBackground", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to create graphics context"])
  }

  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = ctx
  defer { NSGraphicsContext.restoreGraphicsState() }

  let fullRect = NSRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight)

  // Clean sage-ivory vertical gradient (#F4F7F5 top -> #E4EDE7 bottom)
  if let bgGradient = NSGradient(colors: [color(0xE4EDE7), color(0xF4F7F5)]) {
    bgGradient.draw(in: fullRect, angle: 90)
  }

  // Subtle radial sage aura behind the transfer row
  if let glow = NSGradient(colors: [
    color(0x52B788, alpha: 0.14),
    color(0x52B788, alpha: 0.05),
    color(0x52B788, alpha: 0.0),
  ]) {
    let center = pointFromTop(x: canvasWidth / 2.0, y: 208)
    glow.draw(fromCenter: center, radius: 0, toCenter: center, radius: 260, options: [])
  }

  // Header
  drawCenteredText(
    "Grasslook",
    centerYFromTop: 42,
    font: NSFont.systemFont(ofSize: 22, weight: .semibold),
    textColor: color(0x16271E)
  )
  drawCenteredText(
    "Drag Grasslook to Applications to install",
    centerYFromTop: 70,
    font: NSFont.systemFont(ofSize: 13, weight: .regular),
    textColor: color(0x475E52)
  )

  // Drop-zone cards framing both icons and their Finder labels
  drawDropZone(centerX: 180, topY: 122, width: 164, height: 174)
  drawDropZone(centerX: 460, topY: 122, width: 164, height: 174)

  // Direction arrow
  drawArrow(startX: 280, endX: 360, centerY: 196)

  // Open-source footer (no copyright symbol)
  drawCenteredText(
    "macOS 14.0+  ·  Open Source (MIT)",
    centerYFromTop: 356,
    font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
    textColor: color(0x4E6659)
  )

  guard let pngData = rep.representation(using: .png, properties: [:]) else {
    throw NSError(domain: "DmgBackground", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
  }
  try pngData.write(to: URL(fileURLWithPath: outputPath))
}

let args = CommandLine.arguments
let out1x = args.count > 1 ? args[1] : "packaging/dmg-background@1x.png"
let out2x = args.count > 2 ? args[2] : "packaging/dmg-background@2x.png"

try renderBackground(scale: 1, outputPath: out1x)
try renderBackground(scale: 2, outputPath: out2x)
