// Рисует иконку PadPilot 1024×1024: swift Scripts/make_icon.swift out.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
    let ctx = NSGraphicsContext.current!.cgContext

    // Основа: «сквиркл» по сетке иконок macOS (824 px в холсте 1024).
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
    ctx.saveGState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    NSColor.black.setFill()
    bodyPath.fill()
    ctx.restoreGState()

    bodyPath.addClip()
    NSGradient(colors: [
        NSColor(calibratedRed: 0.36, green: 0.33, blue: 0.95, alpha: 1),
        NSColor(calibratedRed: 0.11, green: 0.55, blue: 1.0, alpha: 1),
    ])!.draw(in: body, angle: -60)

    // Тачпад.
    let pad = NSRect(x: 215, y: 300, width: 594, height: 420)
    let padPath = NSBezierPath(roundedRect: pad, xRadius: 56, yRadius: 56)
    NSColor.white.withAlphaComponent(0.2).setFill()
    padPath.fill()
    NSColor.white.withAlphaComponent(0.55).setStroke()
    padPath.lineWidth = 10
    padPath.stroke()

    // Угловая зона.
    let corner = NSBezierPath()
    corner.move(to: NSPoint(x: pad.maxX - 120, y: pad.maxY))
    corner.line(to: NSPoint(x: pad.maxX - 56, y: pad.maxY))
    corner.appendArc(withCenter: NSPoint(x: pad.maxX - 56, y: pad.maxY - 56), radius: 56, startAngle: 90, endAngle: 0, clockwise: true)
    corner.line(to: NSPoint(x: pad.maxX, y: pad.maxY - 120))
    corner.lineWidth = 22
    corner.lineCapStyle = .round
    NSColor.white.setStroke()
    corner.stroke()

    // Нарисованная буква «C».
    let c = NSBezierPath()
    c.appendArc(withCenter: NSPoint(x: 470, y: 505), radius: 120, startAngle: 50, endAngle: 310, clockwise: false)
    c.lineWidth = 34
    c.lineCapStyle = .round
    ctx.saveGState()
    let glow = NSShadow()
    glow.shadowColor = NSColor.white.withAlphaComponent(0.8)
    glow.shadowBlurRadius = 30
    glow.set()
    NSColor.white.setStroke()
    c.stroke()
    ctx.restoreGState()

    // Полоса громкости у правого края.
    let bar = NSBezierPath(roundedRect: NSRect(x: pad.maxX - 52, y: pad.minY + 50, width: 18, height: 190), xRadius: 9, yRadius: 9)
    NSColor.white.withAlphaComponent(0.85).setFill()
    bar.fill()
    return true
}

let tiff = image.tiffRepresentation!
let rep = NSBitmapImageRep(data: tiff)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("icon → \(out)")
