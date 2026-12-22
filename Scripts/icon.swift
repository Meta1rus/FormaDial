import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let rgb = CGColorSpaceCreateDeviceRGB()
func color(_ hex: Int) -> CGColor {
    CGColor(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
            blue: Double(hex & 255) / 255, alpha: 1)
}

func draw(_ pixels: Int, to url: URL) throws {
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                      space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let square = CGPath(roundedRect: CGRect(x: 86, y: 86, width: 852, height: 852),
                        cornerWidth: 196, cornerHeight: 196, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12), blur: 20, color: NSColor.black.withAlphaComponent(0.26).cgColor)
    c.addPath(square)
    c.fillPath()
    c.restoreGState()
    c.addPath(square)
    c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: rgb, colors: [color(0x8875ff), color(0x4a37c2)] as CFArray,
                                   locations: [0, 1])!,
                         start: CGPoint(x: 250, y: 950), end: CGPoint(x: 880, y: 120), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.translateBy(x: 512, y: 512)
    c.setLineCap(.round)
    c.setLineWidth(81)
    for i in 0..<4 {
        c.setStrokeColor(color(i == 0 ? 0x8FF2D7 : 0xFFFFFF))
        let a = Double(i) * .pi / 2
        c.addArc(center: .zero, radius: 276, startAngle: a + 0.235, endAngle: a + .pi/2 - 0.235, clockwise: false)
        c.strokePath()
    }
    c.setStrokeColor(color(0xFFFFFF))
    c.setLineJoin(.round)
    c.setLineWidth(56)
    c.move(to: CGPoint(x: -105, y: 0))
    c.addLine(to: CGPoint(x: 105, y: 0))
    c.move(to: CGPoint(x: 25, y: 84))
    c.addLine(to: CGPoint(x: 109, y: 0))
    c.addLine(to: CGPoint(x: 25, y: -84))
    c.strokePath()
    let bitmap = NSBitmapImageRep(cgImage: c.makeImage()!)
    try bitmap.representation(using: .png, properties: [:])!.write(to: url)
}
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try draw(size * scale, to: folder.appendingPathComponent(name))
    }
}
