// Dibuja el icono de ClaudeFilms (1024×1024): tres carátulas en abanico tipo carrusel.
// Uso: swiftc make_icon.swift -o make_icon && ./make_icon salida.png
import AppKit

let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
}

// Fondo: cuadrado redondeado con degradado oscuro
let inset: CGFloat = 100
let bgRect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: NSColor.black.withAlphaComponent(0.5).cgColor)
color(0.07, 0.05, 0.12).setFill()
bgPath.fill()
ctx.restoreGState()
bgPath.addClip()
NSGradient(colors: [color(0.22, 0.08, 0.25), color(0.04, 0.03, 0.08)])!.draw(in: bgRect, angle: -90)
// Resplandor ámbar
NSGradient(colors: [color(1.0, 0.71, 0.24, 0.45), color(1.0, 0.71, 0.24, 0)])!
    .draw(fromCenter: NSPoint(x: size / 2, y: 430), radius: 0, toCenter: NSPoint(x: size / 2, y: 430), radius: 420, options: [])

// Carátulas
func card(center: NSPoint, w: CGFloat, h: CGFloat, angle: CGFloat, colors: [NSColor], brightness: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: angle * .pi / 180)
    let r = NSRect(x: -w / 2, y: -h / 2, width: w, height: h)
    let p = NSBezierPath(roundedRect: r, xRadius: 26, yRadius: 26)
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: NSColor.black.withAlphaComponent(0.6).cgColor)
    colors[0].setFill(); p.fill()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    p.addClip()
    NSGradient(colors: colors)!.draw(in: r, angle: -70)
    color(0, 0, 0, 1 - brightness).setFill(); r.fill(using: .sourceAtop)
    NSColor.white.withAlphaComponent(0.25).setStroke(); p.lineWidth = 6; p.stroke()
    ctx.restoreGState()
}

card(center: NSPoint(x: 330, y: 500), w: 260, h: 390, angle: 14,
     colors: [color(0.15, 0.30, 0.60), color(0.35, 0.15, 0.55)], brightness: 0.7)
card(center: NSPoint(x: 694, y: 500), w: 260, h: 390, angle: -14,
     colors: [color(0.10, 0.45, 0.42), color(0.15, 0.25, 0.50)], brightness: 0.7)
card(center: NSPoint(x: 512, y: 520), w: 310, h: 465, angle: 0,
     colors: [color(1.0, 0.76, 0.30), color(0.98, 0.30, 0.42)], brightness: 1)

// Triángulo de "play" en la carátula central
let tri = NSBezierPath()
tri.move(to: NSPoint(x: 470, y: 450)); tri.line(to: NSPoint(x: 470, y: 590)); tri.line(to: NSPoint(x: 585, y: 520)); tri.close()
NSColor.white.withAlphaComponent(0.92).setFill(); tri.fill()

NSGraphicsContext.restoreGraphicsState()
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Icono guardado en \(out)")
