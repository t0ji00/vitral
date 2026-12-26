import AppKit

/// Dibuja el icono de la app: una carpeta hecha de vidrios de colores.
enum Icono {
    static func hacer(_ salida: URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Icono-\(UUID().uuidString).iconset")
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (n, l) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
            let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: l, pixelsHigh: l, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
            let t = NSAffineTransform(); t.scale(by: CGFloat(l) / 1024); t.concat()
            func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
            NSGradient(starting: c(0.17, 0.18, 0.31), ending: c(0.08, 0.08, 0.16))!.draw(in: NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 190, yRadius: 190), angle: -90)
            // Carpeta con pestaña, partida en vidrios de colores unidos por plomo claro.
            let f = NSBezierPath()
            let R: CGFloat = 58, x0: CGFloat = 196, x1: CGFloat = 828, y0: CGFloat = 270, y1: CGFloat = 668, ty: CGFloat = 762
            f.move(to: NSPoint(x: x0, y: y0 + R))
            f.appendArc(from: NSPoint(x: x0, y: ty), to: NSPoint(x: 330, y: ty), radius: R)
            f.appendArc(from: NSPoint(x: 460, y: ty), to: NSPoint(x: 520, y: y1), radius: 46)
            f.appendArc(from: NSPoint(x: 520, y: y1), to: NSPoint(x: 600, y: y1), radius: 30)
            f.appendArc(from: NSPoint(x: x1, y: y1), to: NSPoint(x: x1, y: y0), radius: R)
            f.appendArc(from: NSPoint(x: x1, y: y0), to: NSPoint(x: x0, y: y0), radius: R)
            f.appendArc(from: NSPoint(x: x0, y: y0), to: NSPoint(x: x0, y: ty), radius: R)
            f.close()
            let P = NSPoint(x: 470, y: 500), Q = NSPoint(x: 640, y: 420)
            func v(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }
            let vidrios: [([NSPoint], NSColor, NSColor)] = [
                ([v(150, 800), v(560, 800), P, v(150, 560)], c(0.45, 0.50, 1.0), c(0.33, 0.36, 0.95)),
                ([v(560, 800), v(900, 800), v(900, 600), Q, P], c(0.35, 0.80, 0.98), c(0.20, 0.58, 0.95)),
                ([v(150, 560), P, v(400, 200), v(150, 200)], c(0.98, 0.42, 0.66), c(0.88, 0.25, 0.55)),
                ([P, Q, v(690, 200), v(400, 200)], c(1.0, 0.80, 0.33), c(0.98, 0.58, 0.25)),
                ([Q, v(900, 600), v(900, 200), v(690, 200)], c(0.42, 0.86, 0.62), c(0.18, 0.68, 0.53))]
            NSGraphicsContext.saveGraphicsState()
            f.addClip()
            for (pts, a, b) in vidrios { let p = NSBezierPath(); p.move(to: pts[0]); pts.dropFirst().forEach { p.line(to: $0) }; p.close(); NSGradient(starting: a, ending: b)!.draw(in: p, angle: -90) }
            c(0.97, 0.97, 1).setStroke()
            for (pts, _, _) in vidrios { let p = NSBezierPath(); p.move(to: pts[0]); pts.dropFirst().forEach { p.line(to: $0) }; p.close(); p.lineWidth = l <= 32 ? 34 : 20; p.lineJoinStyle = .round; p.stroke() }
            NSGradient(starting: c(1, 1, 1, 0.26), ending: c(1, 1, 1, 0))!.draw(in: NSRect(x: 150, y: 520, width: 760, height: 260), angle: -90)
            NSGraphicsContext.restoreGraphicsState()
            c(0.97, 0.97, 1).setStroke(); f.lineWidth = l <= 32 ? 36 : 24; f.stroke()
            NSGraphicsContext.restoreGraphicsState()
            try! r.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("icon_\(n).png"))
        }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", dir.path, "-o", salida.path]
        try! p.run(); p.waitUntilExit()
        try? FileManager.default.removeItem(at: dir)
        exit(p.terminationStatus)
    }
}
