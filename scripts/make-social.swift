// Bannière des README (docs/banner.png) et image d'aperçu du dépôt (docs/social-preview.png, 1280×640).
// Usage, depuis la racine : swift scripts/make-social.swift <capture.png>
// <capture.png> : fenêtre de l'encoche sur fond transparent (`screencapture -o -l<id>`), avec des données fictives.
import AppKit

let graphite = NSColor(srgbRed: 0.09, green: 0.10, blue: 0.12, alpha: 1)
let icon = NSImage(contentsOfFile: "docs/icon-premium-minimal.png")!

func draw(_ w: Int, _ h: Int, radius: CGFloat = 0, to path: String, _ content: (CGFloat, CGFloat) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    let full = NSRect(x: 0, y: 0, width: w, height: h)
    NSBezierPath(roundedRect: full, xRadius: radius, yRadius: radius).addClip()
    NSGradient(starting: NSColor(srgbRed: 0.93, green: 0.94, blue: 0.96, alpha: 1),
               ending: NSColor(srgbRed: 0.66, green: 0.68, blue: 0.73, alpha: 1))!.draw(in: full, angle: 90)
    content(CGFloat(w), CGFloat(h))
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ alpha: CGFloat = 1, kern: CGFloat = 0) -> NSAttributedString {
    NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .kern: kern,
                                               .foregroundColor: graphite.withAlphaComponent(alpha)])
}

/// Encoche fermée, collée au bord haut.
func notch(_ w: CGFloat, _ h: CGFloat, in size: NSSize) {
    let r = h * 0.42, x = (size.width - w) / 2, top = size.height
    let p = NSBezierPath()
    p.move(to: NSPoint(x: x, y: top + 1))
    p.line(to: NSPoint(x: x, y: top - h + r))
    p.appendArc(withCenter: NSPoint(x: x + r, y: top - h + r), radius: r, startAngle: 180, endAngle: 270)
    p.appendArc(withCenter: NSPoint(x: x + w - r, y: top - h + r), radius: r, startAngle: 270, endAngle: 360)
    p.line(to: NSPoint(x: x + w, y: top + 1))
    NSColor.black.setFill(); p.fill()
}

// Sans texte à traduire : la même bannière sert aux deux README.
draw(1520, 460, radius: 36, to: "docs/banner.png") { w, h in
    notch(370, 64, in: NSSize(width: w, height: h))
    let name = text("Vela", 168, .semibold, kern: -5), side: CGFloat = 236, gap: CGFloat = 30
    let x = (w - side - gap - name.size().width) / 2, mid = (h - 64) / 2
    icon.draw(in: NSRect(x: x, y: mid - side / 2, width: side, height: side))
    name.draw(at: NSPoint(x: x + side + gap, y: mid - name.size().height / 2 + 4))
}

let shot = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))!
draw(1280, 640, to: "docs/social-preview.png") { w, h in
    let sw: CGFloat = 900, sh = sw * CGFloat(shot.pixelsHigh) / CGFloat(shot.pixelsWide)
    shot.draw(in: NSRect(x: (w - sw) / 2, y: h - sh, width: sw, height: sh), from: .zero, operation: .sourceOver,
              fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    let lines = [text("Vela", 92, .semibold, kern: -2.5),
                 text("Clipboard, screenshots, files, and AI agents. In your Mac’s notch.", 29, .medium, 0.85),
                 text("macOS 14+  ·  Apple silicon and Intel  ·  Free for personal use", 21, .regular, 0.65)]
    let side: CGFloat = 200, gap: CGFloat = 22, x = (w - side - gap - lines[1].size().width) / 2
    icon.draw(in: NSRect(x: x, y: 52, width: side, height: side))
    for (line, y) in zip(lines, [134, 100, 64] as [CGFloat]) { line.draw(at: NSPoint(x: x + side + gap, y: y)) }
}
