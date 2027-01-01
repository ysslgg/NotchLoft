import AppKit

/// Version monochrome (template) du logo : une encoche d'où sortent deux cartes du presse-papiers.
enum MenuBarIcon {
    /// `badge` ajoute une pastille quand une mise à jour est disponible.
    static func make(badge: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: 19, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()

            // Contour de l'icône
            let frame = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.2, width: 16, height: 15.6),
                                     xRadius: 4.4, yRadius: 4.4)
            frame.lineWidth = 1.3
            frame.stroke()

            // Encoche pleine, collée au bord haut, avec oreilles concaves
            let nx: CGFloat = 5.6, nw: CGFloat = 7.8, top: CGFloat = 16.8, nh: CGFloat = 4.0
            let ear: CGFloat = 1.5, br: CGFloat = 2.2
            let n = NSBezierPath()
            n.move(to: NSPoint(x: nx - ear, y: top))
            n.curve(to: NSPoint(x: nx, y: top - ear),
                    controlPoint1: NSPoint(x: nx - ear * 0.2, y: top), controlPoint2: NSPoint(x: nx, y: top - ear * 0.2))
            n.line(to: NSPoint(x: nx, y: top - nh + br))
            n.curve(to: NSPoint(x: nx + br, y: top - nh),
                    controlPoint1: NSPoint(x: nx, y: top - nh + br * 0.3), controlPoint2: NSPoint(x: nx + br * 0.3, y: top - nh))
            n.line(to: NSPoint(x: nx + nw - br, y: top - nh))
            n.curve(to: NSPoint(x: nx + nw, y: top - nh + br),
                    controlPoint1: NSPoint(x: nx + nw - br * 0.3, y: top - nh), controlPoint2: NSPoint(x: nx + nw, y: top - nh + br * 0.3))
            n.line(to: NSPoint(x: nx + nw, y: top - ear))
            n.curve(to: NSPoint(x: nx + nw + ear, y: top),
                    controlPoint1: NSPoint(x: nx + nw, y: top - ear * 0.2), controlPoint2: NSPoint(x: nx + nw + ear * 0.2, y: top))
            n.close()
            n.fill()

            // Deux cartes du presse-papiers qui sortent de l'encoche : une inclinée derrière, une devant.
            func cardPath(_ r: NSRect, angle: CGFloat) -> NSBezierPath {
                let p = NSBezierPath(roundedRect: r, xRadius: 1.3, yRadius: 1.3)
                var t = AffineTransform(translationByX: r.midX, byY: r.midY)
                t.rotate(byDegrees: angle)
                t.translate(x: -r.midX, y: -r.midY)
                p.transform(using: t)
                return p
            }
            let back = cardPath(NSRect(x: 4.0, y: 3.2, width: 6.0, height: 7.6), angle: 14)
            back.lineWidth = 1.1
            back.stroke()
            let front = NSRect(x: 7.9, y: 2.8, width: 6.8, height: 8.4)
            // Découpe autour de la carte de devant pour la détacher de celle de derrière
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(roundedRect: front.insetBy(dx: -1.0, dy: -1.0), xRadius: 2.2, yRadius: 2.2).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSBezierPath(roundedRect: front, xRadius: 1.4, yRadius: 1.4).fill()
            // Lignes de texte en creux sur la carte de devant
            NSGraphicsContext.current?.compositingOperation = .clear
            for (i, w) in [4.0, 2.8, 3.4].enumerated() {
                NSBezierPath(roundedRect: NSRect(x: 9.3, y: 8.4 - CGFloat(i) * 1.9, width: CGFloat(w), height: 1.0),
                             xRadius: 0.45, yRadius: 0.45).fill()
            }
            NSGraphicsContext.current?.compositingOperation = .sourceOver

            if badge {
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: NSRect(x: 12.2, y: 11.2, width: 7.6, height: 7.6)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSBezierPath(ovalIn: NSRect(x: 13.4, y: 12.4, width: 5.2, height: 5.2)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
