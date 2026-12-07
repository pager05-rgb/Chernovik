import AppKit

func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func line(_ start: NSPoint, _ end: NSPoint, _ first: NSPoint, _ second: NSPoint) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: start)
    path.curve(to: end, controlPoint1: first, controlPoint2: second)
    return path
}

func drawIcon() {
    let plate = NSBezierPath(roundedRect: NSRect(x: 102, y: 112, width: 820, height: 820), xRadius: 176, yRadius: 176)
    NSGraphicsContext.saveGraphicsState()
    let plateShadow = NSShadow()
    plateShadow.shadowColor = color(0x0C233D, alpha: 0.32)
    plateShadow.shadowBlurRadius = 24
    plateShadow.shadowOffset = NSSize(width: 0, height: -15)
    plateShadow.set()
    color(0x325A7C).setFill()
    plate.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(starting: color(0x82ADC5), ending: color(0x274C70))?.draw(in: plate, angle: 302)
    color(0xE3F3FD, alpha: 0.42).setStroke()
    plate.lineWidth = 3
    plate.stroke()

    NSGraphicsContext.saveGraphicsState()
    let tilt = AffineTransform(translationByX: 512, byY: 514)
    var rotation = AffineTransform(rotationByDegrees: -7)
    rotation.append(tilt)
    let cg = CGAffineTransform(a: rotation.m11, b: rotation.m12, c: rotation.m21, d: rotation.m22,
                              tx: rotation.tX, ty: rotation.tY)
    NSGraphicsContext.current?.cgContext.concatenate(cg)

    let page = NSBezierPath()
    page.move(to: NSPoint(x: -241, y: -296))
    page.line(to: NSPoint(x: 178, y: -296))
    page.curve(to: NSPoint(x: 224, y: -252), controlPoint1: NSPoint(x: 202, y: -296),
               controlPoint2: NSPoint(x: 224, y: -278))
    page.line(to: NSPoint(x: 224, y: 213))
    page.line(to: NSPoint(x: 118, y: 320))
    page.line(to: NSPoint(x: -205, y: 320))
    page.curve(to: NSPoint(x: -250, y: 275), controlPoint1: NSPoint(x: -232, y: 320),
               controlPoint2: NSPoint(x: -250, y: 303))
    page.line(to: NSPoint(x: -250, y: -270))
    page.curve(to: NSPoint(x: -241, y: -296), controlPoint1: NSPoint(x: -250, y: -281),
               controlPoint2: NSPoint(x: -247, y: -290))
    page.close()

    NSGraphicsContext.saveGraphicsState()
    let paperShadow = NSShadow()
    paperShadow.shadowColor = color(0x102B45, alpha: 0.56)
    paperShadow.shadowBlurRadius = 35
    paperShadow.shadowOffset = NSSize(width: 0, height: -19)
    paperShadow.set()
    color(0xF5E8CB).setFill()
    page.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0xFFF9EA), ending: color(0xE7D2A9))?.draw(in: page, angle: 287)
    color(0xFEF8E7, alpha: 0.64).setStroke()
    page.lineWidth = 3
    page.stroke()

    let fold = NSBezierPath()
    fold.move(to: NSPoint(x: 118, y: 320))
    fold.line(to: NSPoint(x: 224, y: 213))
    fold.line(to: NSPoint(x: 139, y: 213))
    fold.curve(to: NSPoint(x: 118, y: 236), controlPoint1: NSPoint(x: 125, y: 213),
               controlPoint2: NSPoint(x: 118, y: 220))
    fold.close()
    NSGradient(starting: color(0xC8B28B), ending: color(0xFFFBED))?.draw(in: fold, angle: 66)

    color(0x8E9D96, alpha: 0.50).setStroke()
    for y in [131, 41, -49, -139, -229] {
        let ruled = NSBezierPath()
        ruled.lineWidth = 3
        ruled.move(to: NSPoint(x: -209, y: y))
        ruled.line(to: NSPoint(x: 183, y: y))
        ruled.stroke()
    }

    let marks = [
        line(NSPoint(x: -173, y: 150), NSPoint(x: -36, y: 162), NSPoint(x: -134, y: 186), NSPoint(x: -91, y: 145)),
        line(NSPoint(x: -7, y: 159), NSPoint(x: 137, y: 166), NSPoint(x: 39, y: 174), NSPoint(x: 109, y: 147)),
        line(NSPoint(x: -181, y: 60), NSPoint(x: -13, y: 65), NSPoint(x: -124, y: 78), NSPoint(x: -55, y: 89)),
        line(NSPoint(x: 17, y: 66), NSPoint(x: 108, y: 78), NSPoint(x: 45, y: 54), NSPoint(x: 77, y: 76)),
        line(NSPoint(x: -156, y: -29), NSPoint(x: 34, y: -11), NSPoint(x: -89, y: -45), NSPoint(x: -20, y: 1))
    ]
    color(0x2C5474).setStroke()
    for (index, mark) in marks.enumerated() {
        mark.lineWidth = index.isMultiple(of: 2) ? 15 : 12
        mark.lineCapStyle = .round
        mark.stroke()
    }

    let flourish = line(NSPoint(x: -160, y: -138), NSPoint(x: -47, y: -120),
                        NSPoint(x: -124, y: -149), NSPoint(x: -84, y: -128))
    color(0xA35D43).setStroke()
    flourish.lineCapStyle = .round
    flourish.lineWidth = 12
    flourish.stroke()
    NSGraphicsContext.restoreGraphicsState()
}

func render(pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
    let factor = CGFloat(pixels) / 1024
    context.cgContext.scaleBy(x: factor, y: factor)
    drawIcon()
    return withoutPNGMetadata(bitmap.representation(using: .png, properties: [:])!)
}

// Keep the encoded pixels and color profile without carrying descriptive metadata into the icon.
func withoutPNGMetadata(_ png: Data) -> Data {
    let excluded: Set<String> = ["eXIf", "iTXt", "tEXt", "zTXt", "tIME"]
    var raster = Data(png.prefix(8))
    var offset = 8
    while offset < png.count {
        let length = png[offset ..< offset + 4].reduce(0) { $0 * 256 + Int($1) }
        let tag = String(decoding: png[offset + 4 ..< offset + 8], as: UTF8.self)
        let end = offset + 12 + length
        if !excluded.contains(tag) {
            raster.append(contentsOf: png[offset ..< end])
        }
        offset = end
    }
    return raster
}

// Each ICNS block is a four-byte tag followed by its total length in big-endian order.
func block(_ tag: String, _ payload: Data) -> Data {
    var packet = Data(tag.utf8)
    var length = UInt32(payload.count + 8).bigEndian
    withUnsafeBytes(of: &length) { packet.append(contentsOf: $0) }
    packet.append(payload)
    return packet
}

let sizes = [
    ("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256), ("ic09", 512),
    ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512), ("ic10", 1024)
]
var images = Data()
for (tag, pixels) in sizes { images.append(block(tag, render(pixels: pixels))) }
try block("icns", images).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
