import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let sizes = [(16, "icp4"), (32, "icp5"), (64, "icp6"), (128, "ic07"), (256, "ic08"), (512, "ic09"), (1024, "ic10")]
var images = Data()

func appendLength(_ size: Int, to data: inout Data) {
    var bytes = UInt32(size).bigEndian
    withUnsafeBytes(of: &bytes) { data.append(contentsOf: $0) }
}

for (size, type) in sizes {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let transform = AffineTransform(scale: CGFloat(size) / 512)
    (transform as NSAffineTransform).concat()
    func tile(_ rect: CGRect, radius: CGFloat, color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }

    tile(CGRect(x: 23, y: 23, width: 466, height: 466), radius: 106,
         color: NSColor(srgbRed: 0.08, green: 0.16, blue: 0.15, alpha: 1))
    let mint = NSColor(srgbRed: 0.71, green: 0.93, blue: 0.82, alpha: 1)
    let cream = NSColor(srgbRed: 0.97, green: 0.96, blue: 0.93, alpha: 1)
    tile(CGRect(x: 108, y: 163, width: 296, height: 184), radius: 32, color: cream)
    tile(CGRect(x: 124, y: 180, width: 264, height: 151), radius: 20,
         color: NSColor(srgbRed: 0.13, green: 0.24, blue: 0.22, alpha: 1))
    tile(CGRect(x: 177, y: 263, width: 158, height: 38), radius: 10, color: mint)
    tile(CGRect(x: 161, y: 211, width: 64, height: 24), radius: 7, color: cream)
    tile(CGRect(x: 238, y: 211, width: 113, height: 24), radius: 7, color: cream.withAlphaComponent(0.55))
    NSGraphicsContext.restoreGraphicsState()
    let png = bitmap.representation(using: .png, properties: [:])!
    images.append(Data(type.utf8))
    appendLength(png.count + 8, to: &images)
    images.append(png)
}
var icns = Data("icns".utf8)
appendLength(images.count + 8, to: &icns)
icns.append(images)
try icns.write(to: output)
