import AppKit

let size = 1024
guard
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ),
    let context = NSGraphicsContext(bitmapImageRep: bitmap)
else {
    fatalError("Unable to create icon canvas")
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high

let bounds = NSRect(x: 0, y: 0, width: size, height: size)
let gradient = CGGradient(
    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
    colors: [
        NSColor(red: 0.00, green: 0.663, blue: 0.387, alpha: 1).cgColor,
        NSColor(red: 0.00, green: 0.780, blue: 0.451, alpha: 1).cgColor
    ] as CFArray,
    locations: [0, 1]
)!
context.cgContext.drawLinearGradient(
    gradient,
    start: CGPoint(x: 0, y: size),
    end: CGPoint(x: size, y: 0),
    options: []
)

func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
    // SVG coordinates use a top-left origin; AppKit uses bottom-left.
    NSPoint(x: x, y: CGFloat(size) - y)
}

let star = NSBezierPath()
star.move(to: point(437.472, 203.761))
star.curve(
    to: point(587.528, 203.760),
    controlPoint1: point(463.244, 134.111),
    controlPoint2: point(561.755, 134.111)
)
star.line(to: point(628.311, 313.975))
star.curve(
    to: point(711.025, 396.689),
    controlPoint1: point(642.491, 352.295),
    controlPoint2: point(672.705, 382.509)
)
star.line(to: point(821.240, 437.472))
star.curve(
    to: point(821.240, 587.528),
    controlPoint1: point(890.889, 463.244),
    controlPoint2: point(890.889, 561.755)
)
star.line(to: point(711.025, 628.311))
star.curve(
    to: point(628.311, 711.025),
    controlPoint1: point(672.705, 642.491),
    controlPoint2: point(642.491, 672.705)
)
star.line(to: point(587.528, 821.240))
star.curve(
    to: point(437.472, 821.240),
    controlPoint1: point(561.756, 890.889),
    controlPoint2: point(463.244, 890.889)
)
star.line(to: point(396.689, 711.025))
star.curve(
    to: point(313.975, 628.311),
    controlPoint1: point(382.509, 672.705),
    controlPoint2: point(352.296, 642.491)
)
star.line(to: point(203.761, 587.528))
star.curve(
    to: point(203.760, 437.472),
    controlPoint1: point(134.111, 561.756),
    controlPoint2: point(134.111, 463.245)
)
star.line(to: point(313.975, 396.689))
star.curve(
    to: point(396.689, 313.975),
    controlPoint1: point(352.295, 382.509),
    controlPoint2: point(382.509, 352.295)
)
star.close()

NSColor.white.setFill()
star.fill()

NSGraphicsContext.restoreGraphicsState()

guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Unable to encode icon")
}

let output = CommandLine.arguments.dropFirst().first
    ?? "Qingpian/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
try png.write(to: URL(fileURLWithPath: output))
