import AppKit
import CoreGraphics

func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
    CGPoint(x: x, y: y)
}

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
        green: CGFloat((hex >> 8) & 0xff) / 255,
        blue: CGFloat(hex & 0xff) / 255,
        alpha: alpha
    )
}

let size = 1024
let canvas = CGRect(x: 0, y: 0, width: size, height: size)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
guard let context = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fatalError("Could not create the drawing context.")
}

context.clear(canvas)
context.translateBy(x: 0, y: canvas.height)
context.scaleBy(x: 1, y: -1)

// A 636 px circle leaves the surrounding canvas clear for Icon Composer.
let face = CGRect(x: 194, y: 194, width: 636, height: 636)
let gold = CGGradient(
    colorsSpace: colorSpace,
    colors: [color(0xffe999), color(0xffd65e), color(0xffbd38)] as CFArray,
    locations: [0, 0.56, 1]
)!
context.saveGState()
context.addEllipse(in: face)
context.clip()
context.drawRadialGradient(
    gold,
    startCenter: point(428, 345),
    startRadius: 32,
    endCenter: point(512, 500),
    endRadius: 365,
    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
)
context.restoreGState()

// A single feathered highlight follows the curve of the upper-left edge.
let glint = CGGradient(
    colorsSpace: colorSpace,
    colors: [color(0xffffff, alpha: 0.82), color(0xffffff, alpha: 0.52),
             color(0xffffff, alpha: 0)] as CFArray,
    locations: [0, 0.48, 1]
)!
context.saveGState()
context.translateBy(x: 372, y: 304)
context.rotate(by: -.pi / 5.5)
context.scaleBy(x: 80, y: 25)
context.drawRadialGradient(
    glint,
    startCenter: .zero,
    startRadius: 0,
    endCenter: .zero,
    endRadius: 1,
    options: []
)
context.restoreGState()

context.setFillColor(color(0xef6d64, alpha: 0.82))
context.fillEllipse(in: CGRect(x: 286, y: 511, width: 105, height: 58))
context.fillEllipse(in: CGRect(x: 633, y: 511, width: 105, height: 58))

let expression = color(0x42221f)
context.setStrokeColor(expression)
context.setLineWidth(42)
context.setLineCap(.round)
context.move(to: point(330, 474))
context.addCurve(to: point(460, 474), control1: point(360, 402), control2: point(429, 402))
context.move(to: point(563, 473))
context.addCurve(to: point(691, 455), control1: point(592, 418), control2: point(652, 409))
context.strokePath()

let smile = CGMutablePath()
smile.move(to: point(390, 523))
smile.addCurve(to: point(634, 523), control1: point(457, 555), control2: point(567, 555))
smile.addCurve(to: point(661, 545), control1: point(649, 516), control2: point(663, 529))
smile.addCurve(to: point(512, 719), control1: point(652, 644), control2: point(599, 719))
smile.addCurve(to: point(363, 545), control1: point(425, 719), control2: point(372, 644))
smile.addCurve(to: point(390, 523), control1: point(361, 529), control2: point(375, 516))
smile.closeSubpath()
context.setFillColor(expression)
context.addPath(smile)
context.fillPath()

let tongue = CGMutablePath()
tongue.move(to: point(410, 693))
tongue.addCurve(to: point(507, 647), control1: point(424, 643), control2: point(473, 628))
tongue.addCurve(to: point(614, 693), control1: point(545, 627), control2: point(598, 642))
tongue.addLine(to: point(614, 735))
tongue.addLine(to: point(410, 735))
tongue.closeSubpath()
context.saveGState()
context.addPath(smile)
context.clip()
context.setFillColor(color(0xff858b))
context.addPath(tongue)
context.fillPath()
context.restoreGState()

guard let image = context.makeImage(),
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
    fatalError("Could not encode the face as PNG.")
}

let assets = URL(fileURLWithPath: "/Users/jesse/code/meemo/icon-src/Assets", isDirectory: true)
let output = assets.appendingPathComponent("meemo-face.png")
do {
    try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
    try png.write(to: output, options: .atomic)
    print("Wrote \(output.path) (\(size)x\(size))")
} catch {
    fatalError("Could not write \(output.path): \(error.localizedDescription)")
}
