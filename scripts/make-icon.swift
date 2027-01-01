// Découpe les deux icônes de Vela dans la planche validée (docs/Vela.png) et écrit leurs fichiers .iconset.
// Usage : swift scripts/make-icon.swift <planche.png> <dossier de sortie>
//
// Dans la planche, chaque icône mesure environ 606 px. Toutes les tailles jusqu'à 512 px en sont donc réduites. Seule celle
// de 1024 px (icône de 824 px) est agrandie, 1,36 fois : elle n'a pas plus de détails que la planche.
import AppKit
import CoreImage

let arguments = CommandLine.arguments
guard arguments.count == 3, let data = try? Data(contentsOf: URL(fileURLWithPath: arguments[1])),
      let sheet = NSBitmapImageRep(data: data)?.cgImage, sheet.width == 1536, sheet.height == 1024 else {
    fatalError("Usage : make-icon.swift <planche 1536 × 1024> <dossier>")
}
let out = URL(fileURLWithPath: arguments[2], isDirectory: true)
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

/// Une icône de la planche : son cadre mesuré au pixel, et la courbe de ses coins (rayon en part du demi-côté, exposant).
struct Tile {
    let name: String
    let frame: CGRect
    let radius: CGFloat
    let exponent: CGFloat
}
let tiles = [
    Tile(name: "AppIcon", frame: CGRect(x: 801, y: 178, width: 607, height: 606), radius: 0.627, exponent: 2.3),
    Tile(name: "VelaGlass", frame: CGRect(x: 125, y: 175, width: 602, height: 609), radius: 0.627, exponent: 2.25),
]

/// Le bord de la planche se mêle au fond beige sur un pixel : on le laisse hors du contour.
let trim: CGFloat = 1.5

/// Carré à coins continus, tracé point par point pour suivre exactement le contour d'origine.
func outline(_ body: CGRect, _ t: Tile) -> CGPath {
    let h = body.width / 2, r = h * t.radius, path = CGMutablePath()
    for quarter in 0..<4 {
        for step in 0...90 {
            let a = CGFloat(step) * .pi / 180
            let x = h - r + r * pow(cos(a), 2 / t.exponent), y = h - r + r * pow(sin(a), 2 / t.exponent)
            let (u, v) = [(x, y), (-y, x), (-x, -y), (y, -x)][quarter]
            let p = CGPoint(x: body.midX + u, y: body.midY + v)
            if quarter == 0, step == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
    }
    path.closeSubpath()
    return path
}

/// Agrandissement de Lanczos : plus net que l'interpolation de Core Graphics, sans rien inventer.
func enlarged(_ image: CGImage, by scale: CGFloat) -> CGImage {
    let f = CIFilter(name: "CILanczosScaleTransform", parameters: [
        kCIInputImageKey: CIImage(cgImage: image).clampedToExtent(), kCIInputScaleKey: scale, kCIInputAspectRatioKey: 1])!
    let size = CGRect(x: 0, y: 0, width: (CGFloat(image.width) * scale).rounded(), height: (CGFloat(image.height) * scale).rounded())
    return CIContext(options: [.workingColorSpace: sRGB]).createCGImage(f.outputImage!, from: size, format: .RGBA8, colorSpace: sRGB)!
}

/// Gabarit macOS : une icône de 824 px au centre de 1024, avec une ombre douce.
func icon(_ t: Tile, _ size: Int) -> CGImage {
    let k = CGFloat(size) / 1024, body = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    let shape = outline(body, t)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: CGColor(colorSpace: sRGB, components: [0, 0, 0, 0.3])!)
    c.addPath(shape); c.setFillColor(CGColor(colorSpace: sRGB, components: [0.3, 0.3, 0.32, 1])!); c.fillPath()
    c.restoreGState()
    c.addPath(shape); c.clip()
    var art = sheet.cropping(to: t.frame)!
    let scale = body.width / t.frame.width
    if scale > 1 { art = enlarged(art, by: scale) }
    c.draw(art, in: body.insetBy(dx: -trim * scale, dy: -trim * scale))
    return c.makeImage()!
}

for t in tiles {
    let set = out.appendingPathComponent("\(t.name).iconset", isDirectory: true)
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let png = NSBitmapImageRep(cgImage: icon(t, points * scale)).representation(using: .png, properties: [:])!
            try png.write(to: set.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
        }
    }
}
