// Génère l'icône NotchLoft (1024 px). Usage : swift scripts/make-icon.swift <sortie.png>
// Motif : une encoche d'où sortent, en éventail, trois cartes du presse-papiers (texte, couleur, image).
import AppKit
import CoreGraphics

let S: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r, g, b, a])! }
func hex(_ v: Int, _ a: CGFloat = 1) -> CGColor {
    col(CGFloat((v >> 16) & 0xff) / 255, CGFloat((v >> 8) & 0xff) / 255, CGFloat(v & 0xff) / 255, a)
}
func grad(_ cols: [CGColor], _ locs: [CGFloat]) -> CGGradient { CGGradient(colorsSpace: cs, colors: cols as CFArray, locations: locs)! }
func rr(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }

// Squircle macOS : 824 px dans un canvas de 1024 (marges pour l'ombre).
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = rr(body, 186)

// Ombre portée douce
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: col(0.02, 0.05, 0.2, 0.35))
ctx.addPath(squircle); ctx.setFillColor(hex(0x2346E0)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(squircle); ctx.clip()

// Fond : bleu profond en haut, bleu ciel en bas
ctx.drawLinearGradient(grad([hex(0x1430C8), hex(0x2F6BF2), hex(0x8CC6FF)], [0, 0.5, 1]),
                       start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
// Reflet clair en bas
ctx.drawRadialGradient(grad([col(1, 1, 1, 0.35), col(1, 1, 1, 0)], [0, 1]),
                       startCenter: CGPoint(x: 512, y: 60), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 60), endRadius: 520, options: [])

// Encoche : bloc noir collé au bord haut, coins bas arrondis, petites « oreilles » concaves
let nW: CGFloat = 430, nH: CGFloat = 150, nTop: CGFloat = 924, nR: CGFloat = 64, ear: CGFloat = 34
let nx0 = 512 - nW / 2, nx1 = 512 + nW / 2
let notch = CGMutablePath()
notch.move(to: CGPoint(x: nx0 - ear, y: nTop + 2))
notch.addQuadCurve(to: CGPoint(x: nx0, y: nTop - ear), control: CGPoint(x: nx0, y: nTop + 2))
notch.addLine(to: CGPoint(x: nx0, y: nTop - nH + nR))
notch.addQuadCurve(to: CGPoint(x: nx0 + nR, y: nTop - nH), control: CGPoint(x: nx0, y: nTop - nH))
notch.addLine(to: CGPoint(x: nx1 - nR, y: nTop - nH))
notch.addQuadCurve(to: CGPoint(x: nx1, y: nTop - nH + nR), control: CGPoint(x: nx1, y: nTop - nH))
notch.addLine(to: CGPoint(x: nx1, y: nTop - ear))
notch.addQuadCurve(to: CGPoint(x: nx1 + ear, y: nTop + 2), control: CGPoint(x: nx1, y: nTop + 2))
notch.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: col(0, 0.02, 0.15, 0.45))
ctx.addPath(notch); ctx.setFillColor(hex(0x05060B)); ctx.fillPath()
ctx.restoreGState()
// Caméra
ctx.setFillColor(hex(0x1B2033))
ctx.fillEllipse(in: CGRect(x: 512 - 13, y: nTop - 62 - 13, width: 26, height: 26))
ctx.setFillColor(hex(0x3A4A8A, 0.8))
ctx.fillEllipse(in: CGRect(x: 512 - 5, y: nTop - 62 - 1, width: 8, height: 8))

// Cartes
let cardW: CGFloat = 268, cardH: CGFloat = 330, cardR: CGFloat = 50

func card(center: CGPoint, angle: CGFloat, draw: (CGRect) -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: angle * .pi / 180)
    let r = CGRect(x: -cardW / 2, y: -cardH / 2, width: cardW, height: cardH)
    let p = rr(r, cardR)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: col(0.02, 0.06, 0.25, 0.5))
    ctx.addPath(p); ctx.setFillColor(hex(0xFFFFFF)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(p); ctx.clip()
    draw(r)
    ctx.restoreGState()
    // Liseré clair
    ctx.addPath(rr(r.insetBy(dx: 1.5, dy: 1.5), cardR - 1.5))
    ctx.setStrokeColor(col(1, 1, 1, 0.55)); ctx.setLineWidth(3); ctx.strokePath()
    ctx.restoreGState()
}

/// Légende en bas d'une carte : dégradé sombre, une ligne de titre et une pastille de raccourci.
func caption(_ r: CGRect, dark: Bool) {
    if dark {
        ctx.drawLinearGradient(grad([col(0, 0, 0, 0), col(0, 0, 0, 0.55)], [0, 1]),
                               start: CGPoint(x: 0, y: r.minY + 120), end: CGPoint(x: 0, y: r.minY), options: [])
    }
    let c = dark ? col(1, 1, 1, 0.95) : hex(0x1D2240, 0.85)
    ctx.addPath(rr(CGRect(x: r.minX + 26, y: r.minY + 58, width: 120, height: 18), 9)); ctx.setFillColor(c); ctx.fillPath()
    ctx.addPath(rr(CGRect(x: r.minX + 26, y: r.minY + 28, width: 70, height: 14), 7))
    ctx.setFillColor(dark ? col(1, 1, 1, 0.55) : hex(0x1D2240, 0.35)); ctx.fillPath()
    ctx.addPath(rr(CGRect(x: r.maxX - 74, y: r.minY + 24, width: 48, height: 24), 7))
    ctx.setFillColor(dark ? col(0, 0, 0, 0.45) : hex(0x1D2240, 0.12)); ctx.fillPath()
}

let cy: CGFloat = 500

// Gauche : texte
card(center: CGPoint(x: 334, y: cy - 14), angle: 13) { r in
    ctx.setFillColor(hex(0xF4F6FF)); ctx.fill(r)
    ctx.addPath(rr(CGRect(x: r.minX + 30, y: r.maxY - 68, width: 140, height: 24), 12))
    ctx.setFillColor(hex(0x2F6BF2)); ctx.fillPath()
    for (i, w) in [200, 170, 196, 140, 180, 110].enumerated() {
        ctx.addPath(rr(CGRect(x: r.minX + 30, y: r.maxY - 112 - CGFloat(i) * 34, width: CGFloat(w), height: 15), 7.5))
        ctx.setFillColor(hex(0x1D2240, 0.16)); ctx.fillPath()
    }
}

// Droite : image
card(center: CGPoint(x: 690, y: cy - 14), angle: -13) { r in
    ctx.drawLinearGradient(grad([hex(0xFFB36B), hex(0xFF7A8A), hex(0x8E6BFF)], [0, 0.5, 1]),
                           start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.minY), options: [])
    ctx.setFillColor(hex(0xFFF1C9)); ctx.fillEllipse(in: CGRect(x: r.maxX - 96, y: r.maxY - 104, width: 58, height: 58))
    let m = CGMutablePath()
    m.move(to: CGPoint(x: r.minX, y: r.minY + 90))
    m.addLine(to: CGPoint(x: r.minX + 80, y: r.minY + 170))
    m.addLine(to: CGPoint(x: r.minX + 130, y: r.minY + 125))
    m.addLine(to: CGPoint(x: r.minX + 190, y: r.minY + 195))
    m.addLine(to: CGPoint(x: r.maxX, y: r.minY + 110))
    m.addLine(to: CGPoint(x: r.maxX, y: r.minY)); m.addLine(to: CGPoint(x: r.minX, y: r.minY)); m.closeSubpath()
    ctx.addPath(m); ctx.setFillColor(hex(0x3A2A8C)); ctx.fillPath()
    caption(r, dark: true)
}

// Centre, devant : couleur
card(center: CGPoint(x: 512, y: cy + 18), angle: 0) { r in
    ctx.drawLinearGradient(grad([hex(0xB98CFF), hex(0xFF6FB5)], [0, 1]),
                           start: CGPoint(x: r.minX, y: r.maxY), end: CGPoint(x: r.maxX, y: r.minY), options: [])
    caption(r, dark: true)
}
ctx.restoreGState()

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("✓ \(out)")
