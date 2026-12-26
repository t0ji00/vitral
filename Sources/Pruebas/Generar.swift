import AppKit
import Nucleo

/// Crea la carpeta de pruebas con contenido inventado.
enum Generar {
    static func paisaje(_ u: URL, _ cielo: [UInt32], _ suelo: UInt32, sol: NSPoint, picos: [(CGFloat, CGFloat)]) {
        func c(_ h: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }
        let W = 1200, H = 800
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        NSGradient(colors: cielo.map(c))!.draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -90)
        NSColor(white: 1, alpha: 0.85).setFill(); NSBezierPath(ovalIn: NSRect(x: sol.x, y: sol.y, width: 130, height: 130)).fill()
        for (k, a) in [(1.0, 0.45), (0.62, 1.0)] {
            let p = NSBezierPath(); p.move(to: .zero)
            for (x, y) in picos { p.line(to: NSPoint(x: x, y: y * k)) }
            p.line(to: NSPoint(x: W, y: 0)); p.close()
            c(suelo).withAlphaComponent(a).setFill(); p.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        try! r.representation(using: .png, properties: [:])!.write(to: u)
    }
    static func pdf(_ u: URL, _ titulo: String) {
        var caja = CGRect(x: 0, y: 0, width: 595, height: 842)
        let g = CGContext(u as CFURL, mediaBox: &caja, nil)!
        g.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: false)
        (titulo as NSString).draw(at: NSPoint(x: 60, y: 730), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 34)])
        for i in 0..<16 { NSColor(white: 0.8, alpha: 1).setFill(); NSRect(x: 60, y: 680 - i * 34, width: i % 4 == 3 ? 260 : 470, height: 10).fill() }
        NSGraphicsContext.restoreGraphicsState(); g.endPDFPage(); g.closePDF()
    }
    static func hacer(_ raiz: URL) {
        let fm = FileManager.default
        func d(_ p: String) -> URL { let u = raiz.appendingPathComponent(p); try! fm.createDirectory(at: u, withIntermediateDirectories: true); return u }
        func t(_ p: String, _ s: String) { try! s.write(to: raiz.appendingPathComponent(p), atomically: true, encoding: .utf8) }
        ["Escritorio", "Documentos/Contratos", "Documentos/Facturas 2026", "Descargas", "Fotos/Verano", "Proyectos/Web Acme/Diseño", "Proyectos/Web Acme/Código", "Proyectos/Boletín", "Proyectos/Vídeo de presentación"].forEach { _ = d($0) }
        let f = d("Fotos")
        let p1: [(CGFloat, CGFloat)] = [(0, 260), (200, 430), (380, 300), (620, 560), (840, 330), (1000, 420), (1200, 250)], p2: [(CGFloat, CGFloat)] = [(0, 200), (400, 230), (800, 190), (1200, 240)]
        let fotos: [(String, [UInt32], UInt32, NSPoint, [(CGFloat, CGFloat)])] = [
            ("Playa al atardecer.png", [0xF27B50, 0xFFD08A], 0x2B5876, NSPoint(x: 560, y: 260), p2), ("Montaña.png", [0x5B8DEF, 0xDCEBFF], 0x37475A, NSPoint(x: 900, y: 580), p1),
            ("Bosque.png", [0x9AD0C2, 0xF1FADA], 0x265A47, NSPoint(x: 200, y: 560), p1), ("Lago.png", [0x6A85B6, 0xE8D9F0], 0x3F5E84, NSPoint(x: 760, y: 480), p2),
            ("Desierto.png", [0xFFB75E, 0xFFE9C7], 0xB5652B, NSPoint(x: 330, y: 520), p2), ("Noche en la ciudad.png", [0x0F1B3D, 0x47397A], 0x0B0E1C, NSPoint(x: 940, y: 600), p1),
            ("Amanecer.png", [0xC86DD7, 0xFFC3A0], 0x5A3A6E, NSPoint(x: 540, y: 330), p1), ("Nieve.png", [0xA7C7E7, 0xFFFFFF], 0x8DA5BE, NSPoint(x: 160, y: 600), p1),
            ("Jardín.png", [0xB8E986, 0xF8FFE8], 0x3E8E41, NSPoint(x: 820, y: 560), p2), ("Tormenta.png", [0x3B4252, 0x8A96A8], 0x20242D, NSPoint(x: 420, y: 610), p1), ("Costa.png", [0x43C6AC, 0xF8FFAE], 0x1D6A72, NSPoint(x: 640, y: 540), p2)]
        for (n, c, s, sol, p) in fotos { paisaje(f.appendingPathComponent(n), c, s, sol: sol, picos: p) }
        for n in ["Informe anual.pdf", "Guía de estilo.pdf", "Contratos/Acuerdo Acme.pdf"] { pdf(raiz.appendingPathComponent("Documentos/" + n), (n as NSString).lastPathComponent.replacingOccurrences(of: ".pdf", with: "")) }
        t("Documentos/Presupuesto 2027.csv", "Concepto,Importe\n" + (1...400).map { "Partida \($0),\($0 * 137)" }.joined(separator: "\n"))
        for n in ["Acta borrador.txt", "acta final.txt", "Propuesta borrador.txt", "Ideas ✨.md", "Lista de la compra.txt", "Notas de la reunión.md", "Currículum.rtf"] { t("Documentos/" + n, String(repeating: "Texto inventado para las pruebas de MiArchivos.\n", count: n.count * 3)) }
        for n in ["index.html", "estilos.css", "app.js", "LÉEME.md"] { t("Proyectos/Web Acme/Código/" + n, "/* ejemplo */\n") }
        paisaje(raiz.appendingPathComponent("Proyectos/Web Acme/Diseño/Portada.png"), [0x5B67F8, 0xEE4699], 0x1B1B40, sol: NSPoint(x: 700, y: 480), picos: p2)
        paisaje(raiz.appendingPathComponent("Proyectos/Web Acme/Diseño/Logotipo.png"), [0xFFFFFF, 0xE6E8FF], 0x5B67F8, sol: NSPoint(x: 200, y: 480), picos: p1)
        t("Proyectos/Web Acme/Diseño/Paleta.json", "{}"); t("Proyectos/Web Acme/Plan.md", "# Plan\n")
        for n in ["manual-impresora.pdf", "mapa.pdf"] { pdf(raiz.appendingPathComponent("Descargas/" + n), n) }
        for (n, k) in [("vídeo-demo.mov", 3_400_000), ("música.m4a", 1_200_000), ("instalador.dmg", 5_100_000), ("copia.zip", 800_000)] { try! Data(count: k).write(to: raiz.appendingPathComponent("Descargas/" + n)) }
        // Fechas variadas y etiquetas.
        let e = fm.enumerator(at: raiz, includingPropertiesForKeys: nil)!
        for case let u as URL in e { let s = u.path.utf8.reduce(7) { ($0 &* 31 &+ Int($1)) & 0xFFFFFF }; try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_798_000_000 - Double(s % 20_000_000))], ofItemAtPath: u.path) }
        for (p, x) in [("Fotos/Playa al atardecer.png", ["Naranja"]), ("Fotos/Bosque.png", ["Verde", "Azul"]), ("Documentos/Informe anual.pdf", ["Rojo"]), ("Documentos/Presupuesto 2027.csv", ["Verde"]), ("Documentos/Contratos", ["Morado"]), ("Proyectos/Web Acme", ["Azul"])] {
            try! Etiquetas.poner(x, en: raiz.appendingPathComponent(p))
        }
        let m = d("Diez mil"), ex = ["txt", "jpg", "pdf", "md", "csv", "png", "mov", "swift"]
        DispatchQueue.concurrentPerform(iterations: 10) { b in
            for i in (b * 1000)..<(b * 1000 + 1000) { try! Data(count: i % 700 + 1).write(to: m.appendingPathComponent(String(format: "Archivo de ejemplo %05d.%@", i, ex[i % 8]))) }
        }
        print("Carpeta de pruebas lista")
    }
}
