import AppKit

/// Version monochrome (template) du logo : le V de Vela, avec l'encoche creusée dans son bord haut et son pli.
enum MenuBarIcon {
    static let size = NSSize(width: 19, height: 18)

    /// `badge` ajoute une pastille quand une mise à jour est disponible.
    static func make(badge: Bool = false) -> NSImage {
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()
            letter().fill()

            // Le pli, en creux : il détache le ruban de droite, comme sur l'icône de l'app.
            NSGraphicsContext.current?.compositingOperation = .clear
            let fold = NSBezierPath()
            fold.move(to: point(292, 190))
            fold.line(to: point(213, 327))
            fold.curve(to: point(176, 346), controlPoint1: point(203, 344), controlPoint2: point(191, 351))
            fold.lineWidth = 1
            fold.stroke()
            NSGraphicsContext.current?.compositingOperation = .sourceOver

            // En bas à droite, dans le vide laissé par la pointe : les deux branches du V restent entières.
            if badge {
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: NSRect(x: 12.2, y: 0.8, width: 7.6, height: 7.6)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSBezierPath(ovalIn: NSRect(x: 13.4, y: 2, width: 5.2, height: 5.2)).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Contour du V, relevé sur l'icône de l'app. L'encoche est un peu plus profonde, pour rester lisible à cette taille.
    private static func letter() -> NSBezierPath {
        let v = NSBezierPath()
        v.move(to: point(110, 153))
        v.line(to: point(180, 153))
        v.curve(to: point(204, 178), controlPoint1: point(196, 153), controlPoint2: point(200, 162))
        v.curve(to: point(230, 205), controlPoint1: point(208, 198), controlPoint2: point(214, 205))
        v.line(to: point(283, 205))
        v.curve(to: point(309, 178), controlPoint1: point(299, 205), controlPoint2: point(305, 198))
        v.curve(to: point(333, 153), controlPoint1: point(313, 162), controlPoint2: point(317, 153))
        v.line(to: point(403, 153))
        v.curve(to: point(412, 169), controlPoint1: point(413, 153), controlPoint2: point(417, 160))
        v.line(to: point(302, 370))
        v.curve(to: point(211, 370), controlPoint1: point(281, 407), controlPoint2: point(232, 407))
        v.line(to: point(101, 169))
        v.curve(to: point(110, 153), controlPoint1: point(96, 160), controlPoint2: point(100, 153))
        v.close()
        return v
    }

    /// Repère de l'icône de l'app (512 points, origine en haut à gauche) ramené à celui de la barre des menus.
    private static func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
        let scale: CGFloat = 0.0525
        return NSPoint(x: size.width / 2 + (x - 256.5) * scale, y: 15.4 - (y - 153) * scale)
    }
}
