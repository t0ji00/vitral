import AppKit
import Nucleo

/// Apps, restos y Papelera inventados, siempre dentro de la carpeta de pruebas.
enum Inventado {
    static let carpetas = ["Aplicaciones", "Biblioteca", "BibliotecaMac", "Caskroom", ".papelera"]
    static func u(_ p: String) -> URL { Entorno.raiz!.appendingPathComponent(p) }
    static func escribe(_ p: String, _ kb: Int = 1) {
        try! FileManager.default.createDirectory(at: u(p).deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data(count: kb * 1000).write(to: u(p))
    }
    static func app(_ n: String, _ id: String, _ v: String, kb: Int, en: String = "Aplicaciones", color: UInt32 = 0x5B67F8, simbolo: String = "app.fill") {
        let a = "\(en)/\(n).app"
        escribe("\(a)/Contents/MacOS/\(n)", kb)
        try! PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id, "CFBundleName": n, "CFBundleShortVersionString": v, "CFBundleExecutable": n, "CFBundlePackageType": "APPL"], format: .xml, options: 0).write(to: u("\(a)/Contents/Info.plist"))
        let i = NSImage(size: NSSize(width: 256, height: 256), flipped: false) { r in
            let p = NSBezierPath(roundedRect: r.insetBy(dx: 24, dy: 24), xRadius: 48, yRadius: 48), c = NSColor(hex: color)
            NSGradient(starting: c, ending: c.blended(withFraction: 0.3, of: .black)!)!.draw(in: p, angle: -90)
            if let s = NSImage(systemSymbolName: simbolo, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 100, weight: .semibold).applying(.init(paletteColors: [.white]))) {
                s.draw(in: NSRect(x: 128 - s.size.width / 2, y: 128 - s.size.height / 2, width: s.size.width, height: s.size.height))
            }
            return true
        }
        NSWorkspace.shared.setIcon(i, forFile: u(a).path)
    }
    static func apps() {
        app("Bitácora", "com.lumen.bitacora", "3.4.1", kb: 84_200, color: 0xF0904C, simbolo: "book.fill")
        app("Bitácora Pro", "com.lumen.bitacora.pro", "3.4.1", kb: 96_000, color: 0xEB5545, simbolo: "book.closed.fill")
        app("Acuarela", "com.lumen.acuarela", "1.9", kb: 212_500, color: 0x3FB3AC, simbolo: "paintbrush.fill")
        app("Metrónomo", "org.compas.metronomo", "2.0.3", kb: 18_400, color: 0x8B5CF0, simbolo: "metronome.fill")
        app("Radar de lluvia", "io.nimbo.radar", "5.1", kb: 47_900, color: 0x4FA9F5, simbolo: "cloud.rain.fill"); escribe("Aplicaciones/Radar de lluvia.app/Contents/_MASReceipt/receipt")
        app("Terminalia", "dev.terminalia.app", "0.18.2", kb: 61_300, color: 0x7C7D88, simbolo: "terminal.fill")
        try! FileManager.default.createDirectory(at: u("Caskroom/terminalia/0.18.2"), withIntermediateDirectories: true)
        try? FileManager.default.createSymbolicLink(at: u("Caskroom/terminalia/0.18.2/Terminalia.app"), withDestinationURL: u("Aplicaciones/Terminalia.app"))
        app("Túnel seguro", "net.tunel.vpn", "7.2", kb: 38_000, color: 0x45B871, simbolo: "lock.shield.fill"); escribe("Aplicaciones/Túnel seguro.app/Contents/Library/SystemExtensions/red.systemextension/x")
        app("Reloj", "com.apple.reloj-inventado", "1.0", kb: 9_000, color: 0x15161C, simbolo: "clock.fill")
        for (p, k) in [("Application Support/com.lumen.bitacora/diario.db", 12_400), ("Caches/com.lumen.bitacora/c", 31_800), ("Preferences/com.lumen.bitacora.plist", 4), ("Containers/com.lumen.bitacora/Data/x", 10), ("Group Containers/group.com.lumen.bitacora/x", 10),
                       ("Logs/com.lumen.bitacora/hoy.log", 260), ("Saved Application State/com.lumen.bitacora.savedState/w", 90), ("LaunchAgents/com.lumen.bitacora.plist", 1), ("Application Support/Bitácora/plantillas", 1_900), ("Application Support/Lumen/licencias", 40),
                       ("Caches/com.lumen.bitacora.ayudante/c", 700), ("Application Support/com.lumen.bitacora.pro/diario.db", 8_000), ("Preferences/com.lumen.bitacora.pro.plist", 4)] { escribe("Biblioteca/" + p, k) }
    }
    static func papelera() {
        let m = Entorno.motor
        for (p, k) in [("Documentos/Borrador de la charla.md", 14), ("Documentos/Facturas viejas/enero.pdf", 230), ("Documentos/Facturas viejas/febrero.pdf", 410), ("Descargas/instalador-antiguo.dmg", 84_000), ("Descargas/captura de pantalla.png", 1_240), ("Escritorio/Lista de regalos.txt", 2), ("Proyectos/Web antigua/index.html", 36), ("Proyectos/Web antigua/fondo.jpg", 5_300)] { escribe(p, k) }
        _ = m.enviarAPapelera(["Documentos/Borrador de la charla.md", "Documentos/Facturas viejas", "Descargas/instalador-antiguo.dmg", "Descargas/captura de pantalla.png", "Escritorio/Lista de regalos.txt", "Proyectos/Web antigua"].map(u))
        // Dos que envió «otra app»: no se sabe de dónde salieron.
        escribe(".papelera/otra-1/Presupuesto reforma.xlsx", 96); escribe(".papelera/otra-2/Vídeo sin título.mov", 148_000)
    }
}
