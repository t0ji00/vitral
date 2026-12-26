import AppKit
import Nucleo

/// Dibuja la ventana de la app en una imagen sin mostrarla ni leer la pantalla.
enum Captura {
    static func esperar(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    static func hacer(_ modo: String, _ salida: URL) {
        let raiz = Entorno.raiz!, a = Ajustes.yo
        func en(_ p: String) -> URL { raiz.appendingPathComponent(p) }
        a.apariencia = ["lista", "ajustes-claro", "iconos-claro", "papelera-claro"].contains(modo) ? .claro : .oscuro
        a.info = ["iconos", "iconos-claro", "lista", "columnas", "previa-pdf", "previa-texto"].contains(modo)
        if ["carpetas-acento", "ajustes-bajo"].contains(modo) { a.carpetasAcento = true }
        if modo == "acento" { a.acento = 0xF6C945 }
        Ajustes.almacen.set(modo.hasPrefix("lista") || modo.hasPrefix("previa") ? "lista" : ["columnas", "buscar"].contains(modo) ? "columnas" : "iconos", forKey: "modo")
        let v = Ventana(en("Fotos"))
        let w = v.window!
        w.setContentSize(NSSize(width: 1240, height: modo == "ajustes-bajo" ? 480 : 780))
        w.setFrameOrigin(NSPoint(x: -5000, y: -5000))
        let p = v.activo!
        func marcar(_ n: [String], _ p: Panel, _ d: String) { p.vista.seleccionar(Set(n.map { en(d + "/" + $0).path }), revelar: false); p.seleccionCambio() }
        w.contentView?.layoutSubtreeIfNeeded()
        switch modo {
        case "iconos", "iconos-claro":
            p.nuevaPestana(en("Documentos")); p.nuevaPestana(en("Proyectos")); p.elegir(0)
            esperar(2); marcar(["Playa al atardecer.png"], p, "Fotos")
        case "lista", "lista-oscuro":
            p.ir(en("Documentos")); esperar(1)
            p.nuevaPestana(en("Fotos")); p.elegir(0)
            esperar(1.5); marcar(["Presupuesto 2027.csv", "Informe anual.pdf"], p, "Documentos")
        case "columnas":
            p.ir(en("Proyectos")); esperar(0.8)
            (p.vista as? VistaColumnas)?.abrirCadena([en("Proyectos"), en("Proyectos/Web Acme"), en("Proyectos/Web Acme/Diseño")]); esperar(1)
            if let c = p.vista as? VistaColumnas, let e = c.columnas.last?.lista.first(where: { !$0.esCarpeta }) { c.seleccionar([e.url.path], revelar: false); p.seleccionCambio() }
        case "previa-pdf": p.ir(en("Documentos")); esperar(1); marcar([modo == "previa-pdf" && FileManager.default.fileExists(atPath: en("Documentos/Memoria.pdf").path) ? "Memoria.pdf" : "Informe anual.pdf"], p, "Documentos")
        case "previa-texto": p.ir(en("Documentos")); esperar(1); marcar(["Notas de la reunión.md"], p, "Documentos")
        case "dos-paneles", "acento", "progreso":
            v.alternarDoble(nil); esperar(0.3)
            let o = v.paneles[1]
            o.cambiarModo(.lista); o.ir(en("Descargas"))
            v.activar(p); esperar(1.5)
            marcar(["Bosque.png", "Montaña.png", "Lago.png"], p, "Fotos")
            Operaciones.yo.simular("Copiando 3 elementos", .init(hecho: 64, total: 100, actual: "Montaña.png"))
        case "renombrar":
            esperar(1)
            var r = Regla(); r.modo = .formato; r.base = "Viaje a la costa"; r.cifras = 3
            v.renombrarLote(p.visibles.filter { !$0.esCarpeta }, regla: r)
        case "renombrar-conflicto":
            p.ir(en("Documentos")); esperar(1)
            var r = Regla(); r.modo = .reemplazar; r.buscar = "borrador"; r.poner = "final"
            v.renombrarLote(p.visibles.filter { !$0.esCarpeta }, regla: r)
        case "carpetas-acento": p.ir(en("Proyectos/Web Acme")); esperar(0.5); p.ir(en("Proyectos")); esperar(1); marcar(["Web Acme"], p, "Proyectos")
        case "ajustes", "ajustes-claro", "ajustes-bajo": v.mostrarAjustes(nil)
        case "papelera", "papelera-permiso", "papelera-vaciar", "papelera-claro":
            Inventado.papelera(); if modo == "papelera-permiso" { AccesoPapelera.simulado = .porPedir }
            v.abrirSeccion(.papelera); esperar(1)
            let s = v.seccion as! SeccionPapelera
            if modo == "papelera-vaciar" { s.vaciar() } else { s.seleccionar(["Facturas viejas", "captura de pantalla.png"]) }
        case "apps", "desinstalar":
            Inventado.apps(); v.abrirSeccion(.aplicaciones); esperar(1.2)
            let s = v.seccion as! SeccionApps
            s.seleccionar("Bitácora"); if modo == "desinstalar" { s.desinstalar(); esperar(1) }
        case "buscar": esperar(0.5); v.busqueda.stringValue = "montana"; p.buscar("montana")
        default: print("modo desconocido"); exit(2)
        }
        esperar(1.5)
        guard let vista = w.contentView?.superview else { exit(3) }
        vista.layoutSubtreeIfNeeded(); v.colocarBotones(); vista.display()
        let t = vista.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(t.width * 2), pixelsHigh: Int(t.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { exit(3) }
        rep.size = t
        vista.cacheDisplay(in: vista.bounds, to: rep)
        // Esquinas de ventana.
        let img = NSImage(size: t, flipped: false) { r in
            NSBezierPath(roundedRect: r, xRadius: 26, yRadius: 26).addClip(); rep.draw(in: r); return true
        }
        let fin = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: rep.pixelsWide, pixelsHigh: rep.pixelsHigh, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        fin.size = t
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: fin)
        img.draw(in: NSRect(origin: .zero, size: t)); NSGraphicsContext.restoreGraphicsState()
        try! fin.representation(using: .png, properties: [:])!.write(to: salida)
        print("guardada \(salida.lastPathComponent)")
    }
}
