// En-tête des README (docs/hero*.png, clair et sombre) et image d'aperçu du dépôt (docs/social-preview.png, 1280×640).
// Usage, depuis la racine : swift scripts/make-social.swift <capture-en.png> <capture-fr.png>
// Captures : fenêtre de l'encoche sur fond transparent (`screencapture -o -l<id>`), avec des données fictives.
import AppKit

typealias Theme = (top: NSColor, bottom: NSColor, ink: NSColor)
func gray(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
let silver: Theme = (gray(0.66, 0.68, 0.73), gray(0.93, 0.94, 0.96), gray(0.09, 0.10, 0.12))
let graphite: Theme = (gray(0.34, 0.36, 0.41), gray(0.13, 0.14, 0.17), gray(0.95, 0.96, 0.98))
let icon = NSImage(contentsOfFile: "docs/icon-premium-minimal.png")!

func draw(_ w: Int, _ h: Int, _ theme: Theme, radius: CGFloat = 0, to path: String, _ content: (CGFloat, CGFloat) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    let full = NSRect(x: 0, y: 0, width: w, height: h)
    NSBezierPath(roundedRect: full, xRadius: radius, yRadius: radius).addClip()
    NSGradient(starting: theme.bottom, ending: theme.top)!.draw(in: full, angle: 90)
    content(CGFloat(w), CGFloat(h))
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor, kern: CGFloat = 0) -> NSAttributedString {
    NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .kern: kern, .foregroundColor: color])
}

/// Encoche ouverte, collée au bord haut. Rend la hauteur du panneau, sans la marge transparente de la capture.
@discardableResult
func panel(_ shot: NSBitmapImageRep, width sw: CGFloat, in w: CGFloat, _ h: CGFloat) -> CGFloat {
    let k = sw / CGFloat(shot.pixelsWide), sh = CGFloat(shot.pixelsHigh) * k
    shot.draw(in: NSRect(x: (w - sw) / 2, y: h - sh, width: sw, height: sh), from: .zero, operation: .sourceOver,
              fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    let last = (0..<shot.pixelsHigh).last { (shot.colorAt(x: shot.pixelsWide / 2, y: $0)?.alphaComponent ?? 0) > 0.5 } ?? 0
    return CGFloat(last + 1) * k
}

let shots = CommandLine.arguments.dropFirst().map { NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: $0)))! }

// Le nom est le seul texte ajouté : le reste vient de la capture, dans la langue du README.
for (shot, folder) in zip(shots, ["docs", "docs/fr"]) {
    for (theme, name) in [(silver, "hero"), (graphite, "hero-dark")] {
        draw(1720, 840, theme, radius: 40, to: "\(folder)/\(name).png") { w, h in
            let used = panel(shot, width: CGFloat(shot.pixelsWide), in: w, h)
            let title = text("Vela", 168, .semibold, theme.ink, kern: -5), side: CGFloat = 220, gap: CGFloat = 30
            let x = (w - side - gap - title.size().width) / 2, mid = (h - used) / 2
            icon.draw(in: NSRect(x: x, y: mid - side / 2, width: side, height: side))
            title.draw(at: NSPoint(x: x + side + gap, y: mid - title.size().height / 2 + 4))
        }
    }
}

draw(1280, 640, silver, to: "docs/social-preview.png") { w, h in
    panel(shots[0], width: 900, in: w, h)
    let ink = silver.ink
    let lines = [text("Vela", 92, .semibold, ink, kern: -2.5),
                 text("Clipboard, screenshots, files, and AI agents. In your Mac’s notch.", 29, .medium, ink.withAlphaComponent(0.85)),
                 text("macOS 14+  ·  Apple silicon and Intel  ·  Free for personal use", 21, .regular, ink.withAlphaComponent(0.65))]
    let side: CGFloat = 200, gap: CGFloat = 22, x = (w - side - gap - lines[1].size().width) / 2
    icon.draw(in: NSRect(x: x, y: 52, width: side, height: side))
    for (line, y) in zip(lines, [134, 100, 64] as [CGFloat]) { line.draw(at: NSPoint(x: x + side + gap, y: y)) }
}
