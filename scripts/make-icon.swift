import AppKit
import Foundation

// Compile the two tiles of the approved artwork into macOS iconsets.
let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
guard let sheet = NSBitmapImageRep(data: try Data(contentsOf: base.appendingPathComponent("Vela.png")))?.cgImage,
      sheet.width == 1536, sheet.height == 1024 else { fatalError("Planche Vela incorrecte") }
for (name, x, y, side) in [("AppIcon", 804, 182, 601), ("VelaGlass", 128, 181, 600)] {
    let dir = base.appendingPathComponent(name + ".iconset")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    guard let tile = sheet.cropping(to: CGRect(x:x,y:y,width:side,height:side)) else { fatalError(name) }
    for pt in [16,32,128,256,512] {
        for scale in [1,2] {
            let size = pt * scale
            let n = CGFloat(size)
            let c = CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            let edge = n * 0.805
            c.translateBy(x:(n-edge)/2,y:(n-edge)/2)
            c.scaleBy(x:edge/1000,y:edge/1000)
            c.move(to:CGPoint(x:500,y:0))
            for _ in 0..<4 {
                c.addLine(to:CGPoint(x:697,y:0))
                c.addCurve(to:CGPoint(x:1000,y:303),control1:CGPoint(x:915,y:0),control2:CGPoint(x:1000,y:85))
                c.translateBy(x:1000,y:0)
                c.rotate(by:.pi/2)
            }
            c.closePath()
            c.clip()
            c.interpolationQuality = .high
            c.draw(tile,in:CGRect(x:0,y:0,width:1000,height:1000))
            let png = NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png,properties:[:])!
            let suffix = scale == 2 ? "@2x" : ""
            try png.write(to: dir.appendingPathComponent("icon_\(pt)x\(pt)\(suffix).png"))
        }
    }
}
