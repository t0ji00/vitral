import AppKit

/// Mide los botones de cerrar, minimizar y zoom en ventanas reales, en los momentos en que AppKit suele recolocarlos.
enum PruebaBotones {
    private static var h: FileHandle!, mal = 0
    private static func di(_ s: String) { h.write(Data((s + "\n").utf8)) }
    private static func esperar(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
    @discardableResult private static func hasta(_ s: Double, _ f: () -> Bool) -> Bool { let t = Date().addingTimeInterval(s); while Date() < t { if f() { return true }; esperar(0.05) }; return f() }

    static func empezar(_ v: Ventana, _ app: App, _ salida: String) {
        FileManager.default.createFile(atPath: salida, contents: nil); h = FileHandle(forWritingAtPath: salida)
        Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { _ in
            let w = v.window!
            mirar("al abrir", v)
            for t in [NSSize(width: 760, height: 460), NSSize(width: 1300, height: 820), NSSize(width: 1000, height: 600)] { w.setContentSize(t); mirar("tras redimensionar a \(Int(t.width))×\(Int(t.height)), al momento", v); esperar(0.2); mirar("y después", v) }
            for a in [Apariencia.claro, .oscuro, .sistema] { Ajustes.yo.apariencia = a; esperar(0.3); mirar("tema \(a.rawValue)", v) }
            for c in ["Fotos", "Documentos", "Descargas"] { v.activo.ir(Entorno.raiz!.appendingPathComponent(c)); mirar("al entrar en \(c), al momento", v); esperar(0.2); mirar("y después", v) }
            w.title = "Otro título"; esperar(0.1); mirar("al cambiar el título", v)
            w.isDocumentEdited = true; esperar(0.1); w.isDocumentEdited = false; esperar(0.1); mirar("tras marcar cambios", v)
            let o = app.nuevaVentana(Entorno.inicio); esperar(0.6); mirar("segunda ventana", o); mirar("la primera, sin foco", v)
            w.makeKeyAndOrderFront(nil); esperar(0.3); mirar("al recuperar el foco", v); o.close(); esperar(0.2)
            v.alternarDoble(nil); esperar(0.3); mirar("con dos paneles", v); v.alternarDoble(nil)
            w.miniaturize(nil); hasta(3) { w.isMiniaturized }; esperar(0.5); w.deminiaturize(nil); hasta(3) { !w.isMiniaturized }; esperar(0.6); mirar("tras minimizar y volver", v)
            w.toggleFullScreen(nil); hasta(6) { w.styleMask.contains(.fullScreen) }; esperar(1.5)
            if !w.styleMask.contains(.fullScreen) { mal += 1; di("FALLO no entró en pantalla completa") }
            v.activo.ir(Entorno.raiz!); esperar(0.3)
            w.toggleFullScreen(nil); hasta(6) { !w.styleMask.contains(.fullScreen) }; esperar(1.2); mirar("al salir de pantalla completa", v); v.activo.ir(Entorno.raiz!.appendingPathComponent("Fotos")); mirar("y al navegar después", v)
            let g = v.guardable, k = app.recuperar(g); esperar(0.5); mirar("al reabrir lo guardado", k)
            di(mal == 0 ? "TODO BIEN" : "\(mal) FALLOS"); di("FIN"); exit(0)
        }
    }
    static func medidas(_ v: Ventana) -> (botones: [NSRect], visibles: [NSRect], barra: CGFloat, titulo: CGFloat, alto: CGFloat) {
        let w = v.window!, alto = w.frame.height
        func r(_ x: NSView, _ q: NSRect) -> NSRect { let k = x.convert(q, to: nil); return NSRect(x: k.minX, y: alto - k.maxY, width: k.width, height: k.height) }
        let b = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { w.standardWindowButton($0) }
        return (b.map { r($0, $0.bounds) }, b.map { r($0, $0.visibleRect) }, r(v.bAtras, v.bAtras.bounds).midY, r(v.titulo, v.titulo.bounds).midY, alto)
    }
    /// Fallos de alineación; vacío si todo está bien. Coordenadas desde la esquina superior izquierda.
    static func fallos(_ v: Ventana) -> [String] {
        let m = medidas(v), w = v.window!, marco = w.contentView!.superview!
        var f: [String] = []
        guard m.botones.count == 3 else { return ["faltan botones"] }
        for (i, b) in m.botones.enumerated() {
            if abs(b.midY - m.barra) > 0.51 { f.append("botón \(i + 1): centro a \(b.midY), la barra a \(m.barra)") }
            if m.visibles[i].width < b.width - 0.5 || m.visibles[i].height < b.height - 0.5 { f.append("botón \(i + 1) recortado: \(m.visibles[i]) de \(b)") }
            // Se pulsa en el centro y cerca de los bordes de lo que se ve.
            for (dx, dy) in [(0.0, 0.0), (0, -5), (0, 5), (-5, 0), (5, 0)] {
                let p = NSPoint(x: b.midX + dx, y: m.alto - b.midY - dy)
                let t = marco.hitTest(marco.superview?.convert(p, from: nil) ?? p), q = w.standardWindowButton([.closeButton, .miniaturizeButton, .zoomButton][i])
                if t !== q, t?.isDescendant(of: q!) != true { f.append("botón \(i + 1) no se pulsa en (\(dx), \(dy)): \(t.map { String(describing: type(of: $0)) } ?? "nada")") }
            }
        }
        if abs(m.botones[0].minX - Ventana.margenBotones) > 0.51 { f.append("margen izquierdo \(m.botones[0].minX)") }
        let s = Ventana.separacionEstandar
        for i in 1...2 where abs(m.botones[i].minX - m.botones[i - 1].minX - s) > 0.51 { f.append("separación \(m.botones[i].minX - m.botones[i - 1].minX), estándar \(s)") }
        // Lo que queda bajo la zona de título se sigue pudiendo pulsar.
        for (n, x) in [("Atrás", v.bAtras as NSView), ("búsqueda", v.busqueda)] {
            for dy in [-10.0, 0, 10] {
                let c = x.convert(NSPoint(x: x.bounds.midX, y: x.bounds.midY), to: nil), p = NSPoint(x: c.x, y: c.y + dy)
                let t = marco.hitTest(marco.superview?.convert(p, from: nil) ?? p)
                if t?.isDescendant(of: x) != true { f.append("\(n) no se pulsa en \(dy): \(t.map { String(describing: type(of: $0)) } ?? "nada")") }
            }
        }
        return f
    }
    private static func mirar(_ t: String, _ v: Ventana) {
        let m = medidas(v), f = fallos(v)
        if !f.isEmpty { mal += 1 }
        di("\(f.isEmpty ? "OK   " : "FALLO") \(t): x \(m.botones.map { Double($0.minX) }), centro y \(m.botones.map { Double($0.midY) }), tamaño \(m.botones[0].size), barra \(m.barra), título \(m.titulo)")
        f.forEach { di("        \($0)") }
    }
}
