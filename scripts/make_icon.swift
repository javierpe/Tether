// Dibuja el ícono de la app (teléfono con </> y ondas sobre fondo petróleo) en el catálogo de assets.
// Uso: swift scripts/make_icon.swift   (desde la raíz del repo; solo hace falta al cambiar el dibujo)
import AppKit

let iconset = CommandLine.arguments.dropFirst().first ?? "Tether/Resources/Assets.xcassets/AppIcon.appiconset"
try? FileManager.default.removeItem(atPath: iconset)
try FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)

func hex(_ value: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: 1)
}

func drawIcon(size: CGFloat) -> Data? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024

    // Fondo: cuadro redondeado con el margen de la plantilla de íconos de macOS.
    let body = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let bg = NSBezierPath(roundedRect: body, xRadius: 185 * s, yRadius: 185 * s)
    NSGraphicsContext.current?.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.shadowBlurRadius = 24 * s
    shadow.set()
    hex(0x2F6F7E).setFill()
    bg.fill()
    NSGraphicsContext.current?.restoreGraphicsState()
    NSGradient(starting: hex(0x3E8797), ending: hex(0x13303A))?.draw(in: bg, angle: -90)

    // Teléfono.
    let phone = NSRect(x: 300 * s, y: 230 * s, width: 290 * s, height: 520 * s)
    hex(0xE1EEF1).setFill()
    NSBezierPath(roundedRect: phone, xRadius: 58 * s, yRadius: 58 * s).fill()
    hex(0x13303A).setFill()
    NSBezierPath(roundedRect: phone.insetBy(dx: 28 * s, dy: 28 * s), xRadius: 34 * s, yRadius: 34 * s).fill()
    // Símbolo de código en la pantalla: "</>".
    hex(0x7FBFCB).setStroke()
    let code = NSBezierPath()
    code.lineWidth = 26 * s
    code.lineCapStyle = .round
    code.lineJoinStyle = .round
    let cx = phone.midX, cy = phone.midY
    code.move(to: NSPoint(x: cx - 50 * s, y: cy + 50 * s)); code.line(to: NSPoint(x: cx - 95 * s, y: cy)); code.line(to: NSPoint(x: cx - 50 * s, y: cy - 50 * s))
    code.move(to: NSPoint(x: cx + 50 * s, y: cy + 50 * s)); code.line(to: NSPoint(x: cx + 95 * s, y: cy)); code.line(to: NSPoint(x: cx + 50 * s, y: cy - 50 * s))
    code.move(to: NSPoint(x: cx + 18 * s, y: cy + 62 * s)); code.line(to: NSPoint(x: cx - 18 * s, y: cy - 62 * s))
    code.stroke()

    // Ondas inalámbricas a la derecha del teléfono.
    NSColor.white.setStroke()
    for (radius, alpha) in [(120.0, 1.0), (200.0, 0.75)] {
        let arc = NSBezierPath()
        arc.lineWidth = 40 * s
        arc.lineCapStyle = .round
        arc.appendArc(withCenter: NSPoint(x: 600 * s, y: 600 * s), radius: CGFloat(radius) * s, startAngle: -40, endAngle: 40)
        NSColor.white.withAlphaComponent(alpha).setStroke()
        arc.stroke()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let sizes: [(String, CGFloat)] = [
    ("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64),
    ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512),
    ("512x512", 512), ("512x512@2x", 1024),
]
var images: [String] = []
for (name, px) in sizes {
    guard let data = drawIcon(size: px) else { fatalError("no se pudo dibujar \(name)") }
    try data.write(to: URL(fileURLWithPath: "\(iconset)/icon_\(name).png"))
    let parts = name.split(separator: "@")
    let scale = parts.count > 1 ? String(parts[1]) : "1x"
    images.append(#"    { "filename" : "icon_\#(name).png", "idiom" : "mac", "scale" : "\#(scale)", "size" : "\#(parts[0])" }"#)
}
let contents = "{\n  \"images\" : [\n" + images.joined(separator: ",\n") + "\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
try contents.write(toFile: "\(iconset)/Contents.json", atomically: true, encoding: .utf8)
