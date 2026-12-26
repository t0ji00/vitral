import AppKit
import AVFoundation
import PDFKit
import Quartz
import Nucleo

/// Barra espaciadora y panel de vista previa, con teclas y clics entregados como los del teclado y el ratón.
enum PruebaVista {
    private static var h: FileHandle!, mal = 0
    static func di(_ s: String) { h.write(Data((s + "\n").utf8)) }
    static func si(_ q: String, _ b: Bool, _ d: String = "") { if !b { mal += 1 }; di("\(b ? "  OK   " : "  FALLO") \(q)\(b ? "" : "  [\(d)]")") }
    /// Cada vuelta vacía su memoria temporal, como hace la app en marcha; si no, lo ya soltado seguiría abierto.
    static func esperar(_ s: Double) { let t = Date().addingTimeInterval(s); repeat { autoreleasepool { _ = RunLoop.current.run(mode: .default, before: min(t, Date().addingTimeInterval(0.05))) } } while Date() < t }
    @discardableResult static func hasta(_ s: Double = 4, _ f: () -> Bool) -> Bool { let t = Date().addingTimeInterval(s); while Date() < t { if f() { return true }; esperar(0.03) }; return f() }

    static func tecla(_ w: NSWindow, _ c: UInt16, _ s: String, _ m: NSEvent.ModifierFlags = []) {
        // Como el sistema: va a la ventana con el foco, que puede ser la propia Vista Rápida.
        let d = NSApp.keyWindow ?? w
        for t in [NSEvent.EventType.keyDown, .keyUp] {
            let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: m, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: d.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: c)!
            NSApp.postEvent(e, atStart: false)
        }
        atender(0.12)
    }
    static let espacio = { (w: NSWindow) in tecla(w, 49, " ") }
    static func flecha(_ w: NSWindow, _ c: UInt16) { tecla(w, c, String(UnicodeScalar([123: 0xF702, 124: 0xF703, 125: 0xF701, 126: 0xF700][Int(c)]!)!), [.numericPad, .function]) }
    /// Reparte los eventos en cola como lo hace la app en marcha.
    static func atender(_ s: Double) {
        let t = Date().addingTimeInterval(s)
        while let e = NSApp.nextEvent(matching: .any, until: t, inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
    }
    static func clic(_ v: NSView, _ r: NSRect, _ m: NSEvent.ModifierFlags = []) {
        let w = v.window!, p = v.convert(NSPoint(x: r.midX, y: r.midY), to: nil)
        func e(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: m, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
        NSApp.postEvent(e(.leftMouseDown), atStart: false); NSApp.postEvent(e(.leftMouseUp), atStart: false); atender(0.15)
    }
    static func clicEn(_ n: String, _ p: Panel, _ m: NSEvent.ModifierFlags = []) {
        guard let e = p.visibles.first(where: { $0.nombre == n }) ?? (p.vista as? VistaColumnas)?.columnas.flatMap(\.lista).first(where: { $0.nombre == n }), let (v, r) = p.vista.marcoImagen(e) else { si("se ve \(n)", false); return }
        clic(v, r, m)
        if p.seleccion.contains(where: { $0.nombre == n }) == false { di("     (el clic en \(n) no lo seleccionó: \(r) ventana \(v.convert(r, to: nil)) toca \(v.window!.contentView!.superview!.hitTest(v.convert(NSPoint(x: r.midX, y: r.midY), to: nil)).map { String(describing: type(of: $0)) } ?? "nada"))") }
    }
    static func empezar(_ v: Ventana, _ app: App, _ salida: String) {
        FileManager.default.createFile(atPath: salida, contents: nil); h = FileHandle(forWritingAtPath: salida)
        Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { _ in
            NSApp.activate(); v.window?.makeKeyAndOrderFront(nil); esperar(0.4)
            di("ventana con foco: \(v.window!.isKeyWindow)")
            let a = CommandLine.arguments
            if let i = a.firstIndex(of: "--disco"), a.count > i + 1 { disco(v, URL(fileURLWithPath: a[i + 1])) }
            else if a.contains("--consumo") { consumo(v) }
            else if a.contains("--panel") { panel(v) } else { barra(v, app) }
            try? FileManager.default.removeItem(at: carpeta)
            di(mal == 0 ? "TODO BIEN" : "\(mal) FALLOS"); di("FIN"); exit(0)
        }
    }
    static func textos(_ v: NSView) -> [String] { ((v as? NSTextField).map { [$0.stringValue] } ?? []) + v.subviews.flatMap(textos) }
    static func foco(_ w: NSWindow) -> String { "\(w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil") sel \((w.windowController as? Ventana)?.activo.seleccion.map(\.nombre) ?? []) visible \(QLPreviewPanel.shared()!.isVisible) foco \(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "ninguno")" }

    private static func barra(_ v: Ventana, _ app: App) {
        let w = v.window!, r = Entorno.raiz!, f = r.appendingPathComponent("Fotos"), q = QLPreviewPanel.shared()!
        func visto() -> String? { q.isVisible ? q.currentPreviewItem?.previewItemURL?.lastPathComponent : nil }
        func cerrar() { if q.isVisible { q.orderOut(nil); if !hasta(4, { !q.isVisible }) { di("     (no se cerró)") }; esperar(0.3) }; w.makeKeyAndOrderFront(nil); esperar(0.1) }
        // Justo tras abrir: clic en un archivo y espacio.
        hasta { !v.activo.visibles.isEmpty }
        if let e = v.activo.visibles.first(where: { !$0.esCarpeta }) ?? v.activo.visibles.first { clicEn(e.nombre, v.activo); espacio(w); si("recién abierta, clic y espacio", hasta { visto() == e.nombre }, "\(visto() ?? "nada") \(foco(w))") }
        cerrar()
        for m in ModoVista.allCases {
            let n = "\(m.rawValue): "
            v.activo.ir(r); v.activo.cambiarModo(m); v.activo.ir(f); hasta { (v.activo.vista as? VistaColumnas)?.columnas.last?.lista.isEmpty == false || (m != .columnas && v.activo.visibles.count > 5) }; esperar(0.3)
            clicEn("Lago.png", v.activo); esperar(0.1); espacio(w); si(n + "espacio abre", hasta { visto() == "Lago.png" }, "\(visto() ?? "nada") \(foco(w))")
            esperar(0.4); let a = visto(); flecha(w, m == .iconos ? 124 : 125); si(n + "flecha cambia de archivo", hasta { visto() != nil && visto() != a }, "\(visto() ?? "nada") \(foco(w))")
            si(n + "la selección acompaña", v.activo.seleccion.map(\.nombre) == [visto() ?? ""], "\(v.activo.seleccion.map(\.nombre))")
            espacio(w); si(n + "espacio cierra", hasta { !q.isVisible }, foco(w)); esperar(0.3)
            espacio(w); si(n + "y vuelve a abrir", hasta { q.isVisible }, foco(w)); esperar(1)
            tecla(w, 53, "\u{1B}"); si(n + "Esc cierra", hasta { !q.isVisible }, foco(w)); cerrar()
            tecla(w, 16, "y", .command); si(n + "⌘Y abre", hasta { q.isVisible }); esperar(0.3); tecla(w, 16, "y", .command); si(n + "⌘Y cierra", hasta { !q.isVisible }, foco(w)); cerrar()
            clicEn("Lago.png", v.activo); clicEn("Bosque.png", v.activo, .command); esperar(0.1); espacio(w)
            si(n + "varios seleccionados", hasta { q.isVisible && v.activo.seleccion.count == 2 && v.numberOfPreviewItems(in: q) == 2 }, "\(v.activo.seleccion.map(\.nombre))"); esperar(0.4)
            let b = visto(); flecha(w, 124); si(n + "flecha pasa entre los seleccionados", hasta { visto() != b && visto() != nil } && v.activo.seleccion.count == 2, "\(visto() ?? "nada")"); cerrar()
        }
        v.activo.cambiarModo(.lista)
        // Barra lateral: clic en una carpeta, y luego un archivo; y con el foco en la propia barra.
        let t = v.lateral.tabla
        func pulsarLateral(_ n: String) { for i in 0..<t.numberOfRows { if let c = t.view(atColumn: 0, row: i, makeIfNecessary: true), textos(c).contains(n) { clic(t, t.rect(ofRow: i)); return } }; si("fila lateral \(n)", false) }
        pulsarLateral("Documentos"); hasta { v.activo.pestana.url.lastPathComponent == "Documentos" && !v.activo.visibles.isEmpty }; esperar(0.3)
        flecha(w, 125); espacio(w); si("tras la barra lateral, flecha y espacio", hasta { q.isVisible }, foco(w)); cerrar()
        w.makeFirstResponder(t); espacio(w); si("con el foco en la barra lateral", hasta(1.5) { q.isVisible }, foco(w)); cerrar()
        w.makeFirstResponder(nil); espacio(w); si("sin foco en ningún sitio", hasta(1.5) { q.isVisible }, foco(w)); cerrar()
        clic(v.bAtras.superview!, NSRect(x: -20, y: 5, width: 1, height: 1)); v.activo.enfocar()
        // Búsqueda
        v.activo.ir(f); hasta { v.activo.visibles.count > 5 }; w.makeFirstResponder(v.busqueda); v.busqueda.stringValue = "lago"; v.activo.buscar("lago"); hasta { v.activo.visibles.count == 1 }
        espacio(w); si("escribiendo en el buscador, el espacio es texto", !q.isVisible, foco(w)); v.busqueda.stringValue = "lago"; v.activo.buscar("lago"); hasta { v.activo.visibles.count == 1 }
        w.makeFirstResponder(v.busqueda); flecha(w, 125); esperar(0.2); if v.activo.seleccion.isEmpty { flecha(w, 125) }
        espacio(w); si("resultados: flecha abajo y espacio", hasta { visto() == "Lago.png" }, "\(visto() ?? "nada") \(foco(w))"); cerrar()
        clicEn("Lago.png", v.activo); espacio(w); si("resultados: clic y espacio", hasta { visto() == "Lago.png" }, "\(visto() ?? "nada") \(foco(w))"); cerrar()
        v.busqueda.stringValue = ""; v.activo.buscar(""); hasta { v.activo.visibles.count > 5 }
        // Dos paneles
        v.alternarDoble(nil); esperar(0.4); let o = v.paneles[1]; o.ir(r.appendingPathComponent("Documentos")); hasta { !o.visibles.isEmpty && o.pestana.url.lastPathComponent == "Documentos" }; esperar(0.3)
        let d = o.visibles.first { !$0.esCarpeta }!.nombre
        clicEn(d, o); espacio(w); si("dos paneles: el derecho", hasta { visto() == d }, "\(visto() ?? "nada") \(foco(w))"); cerrar()
        clicEn("Lago.png", v.paneles[0]); espacio(w); si("dos paneles: el izquierdo", hasta { visto() == "Lago.png" }, "\(visto() ?? "nada") \(foco(w))")
        esperar(0.3); clicEn(d, o); si("abierta, clic en el otro panel la cambia", hasta { visto() == d }, "\(visto() ?? "nada") \(foco(w))"); cerrar()
        v.alternarDoble(nil); esperar(0.3)
        // Segunda ventana
        let k = app.nuevaVentana(f); hasta { k.activo.visibles.count > 5 }; esperar(0.3); clicEn("Lago.png", k.activo); espacio(k.window!); si("segunda ventana", hasta { visto() == "Lago.png" }, "\(visto() ?? "nada") \(foco(k.window!))"); cerrar(); k.close(); esperar(0.3)
        w.makeKeyAndOrderFront(nil); v.activo.ir(f); hasta { v.activo.visibles.count > 5 }; esperar(0.3); clicEn("Bosque.png", v.activo); espacio(w); si("y de vuelta en la primera", hasta { visto() == "Bosque.png" }, "\(visto() ?? "nada") \(foco(w))"); cerrar()
        si("menú contextual con Vista Rápida", v.menuContextual(v.activo).items.contains { $0.title == "Vista Rápida" })
    }

    // MARK: Panel
    static var carpeta: URL { Entorno.raiz!.appendingPathComponent("Prueba previa") }
    private static func orden(_ x: String, _ a: [String]) { let p = Process(); p.executableURL = URL(fileURLWithPath: x); p.arguments = a; p.standardError = FileHandle.nullDevice; try? p.run(); p.waitUntilExit() }
    /// Un archivo inventado de cada clase.
    static func muestras() {
        let fm = FileManager.default, c = carpeta, r = Entorno.raiz!
        try? fm.removeItem(at: c); try! fm.createDirectory(at: c.appendingPathComponent("carpeta"), withIntermediateDirectories: true)
        func t(_ n: String, _ s: String) { try! s.write(to: c.appendingPathComponent(n), atomically: true, encoding: .utf8) }
        t("carpeta/uno.txt", "1"); t("carpeta/dos.txt", "2")
        try! fm.copyItem(at: r.appendingPathComponent("Fotos/Lago.png"), to: c.appendingPathComponent("foto.png"))
        let d = PDFDocument()
        for i in 1...6 { let g = NSImage(size: NSSize(width: 400, height: 560), flipped: false) { q in NSColor.white.setFill(); q.fill(); ("Página \(i)" as NSString).draw(at: NSPoint(x: 60, y: 460), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 40), .foregroundColor: NSColor.black]); return true }; d.insert(PDFPage(image: g)!, at: i - 1) }
        d.write(to: c.appendingPathComponent("documento.pdf"))
        d.write(to: c.appendingPathComponent("cerrado.pdf"), withOptions: [.userPasswordOption: "inventada", .ownerPasswordOption: "inventada"])
        t("codigo.swift", "let saludo = \"hola\"\nprint(saludo)\n"); t("tipos.ts", "export const n: number = 1\n"); t("LEEME", "Sin extensión, pero es texto: ñ\n"); t("largo.txt", String(repeating: "línea con eñes\n", count: 40_000))
        t("web.html", "<html><body><img src=\"http://127.0.0.1:9/rastreo.png\"><script>document.title='x'</script>hola</body></html>")
        t("vacio.txt", ""); try! Data((0..<3000).map { UInt8(truncatingIfNeeded: $0 &* 7) }).write(to: c.appendingPathComponent("raro.zzq"))
        t("nube.txt", "esto está en la nube"); mkfifo(c.appendingPathComponent("tuberia.txt").path, 0o600)
        t("formato.rtf", "{\\rtf1\\ansi Texto con {\\b formato}}")
        orden("/usr/bin/say", ["-o", c.appendingPathComponent("voz.aiff").path, "uno dos tres"])
        let tmp = r.appendingPathComponent("tmp-video.mov"); try? fm.removeItem(at: tmp); video(tmp); try! fm.copyItem(at: tmp, to: c.appendingPathComponent("video.mov")); try? fm.removeItem(at: tmp)
        Elemento.simularNube = { $0.lastPathComponent == "nube.txt" }
    }
    private static func video(_ u: URL) {
        guard let w = try? AVAssetWriter(outputURL: u, fileType: .mov) else { return }
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
        w.add(i); w.startWriting(); w.startSession(atSourceTime: .zero)
        for n in 0..<90 {
            hasta { i.isReadyForMoreMediaData }
            var b: CVPixelBuffer?; CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &b); guard let b else { return }
            CVPixelBufferLockBaseAddress(b, []); memset(CVPixelBufferGetBaseAddress(b), Int32(n * 2), CVPixelBufferGetDataSize(b)); CVPixelBufferUnlockBaseAddress(b, [])
            a.append(b, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: 30))
        }
        i.markAsFinished(); var fin = false; w.finishWriting { DispatchQueue.main.async { fin = true } }; hasta { fin }
    }
    private static func elegir(_ n: String, _ v: Ventana) { autoreleasepool { v.activo.vista.seleccionar([v.activo.pestana.url.appendingPathComponent(n).path], revelar: true); v.activo.seleccionCambio() } }
    private static func abiertos() -> [String] {
        // Archivos de la carpeta de muestras que este proceso tiene abiertos.
        (0..<Int32(getdtablesize())).compactMap { f in var b = [CChar](repeating: 0, count: Int(MAXPATHLEN)); return f < 2048 && fcntl(f, F_GETPATH, &b) == 0 ? String(cString: b) : nil }.filter { $0.contains("/Prueba previa/") }.map { ($0 as NSString).lastPathComponent }
    }

    private static func panel(_ v: Ventana) {
        let w = v.window!, p = v.previa
        w.setContentSize(NSSize(width: 1240, height: 780)); v.activo.cambiarModo(.lista); v.activo.ir(carpeta); hasta { v.activo.visibles.count > 12 }
        tecla(w, 35, "p", [.command, .shift]); si("⇧⌘P abre el panel", hasta { v.previaVisible && !v.tarjetaInfo.isHidden && Ajustes.yo.info }, "info \(Ajustes.yo.info) visible \(v.previaVisible) oculta \(v.tarjetaInfo.isHidden) ancho \(w.contentView!.bounds.width) paneles \(v.paneles.count) \(foco(w))")
        if !v.previaVisible { v.alternarInfo(nil) }
        si("sin selección, panel vacío", p.elementos.isEmpty && p.sueltaTodo)
        func ve(_ n: String, _ que: String, _ f: @escaping () -> Bool = { true }) { elegir(n, v); si("\(n): \(que)", hasta { p.descripcion.hasPrefix(que) && f() }, "\(p.descripcion) \(p.info.detalles)") }
        func dato(_ t: String) -> String? { p.info.detalles.first { $0.titulo == t }?.valor }
        ve("foto.png", "imagen") { dato("Dimensiones")?.contains("×") == true }
        ve("documento.pdf", "pdf") { dato("Páginas") == "6" }
        si("PDF: empieza en la 1", p.paginaActual == 1, "\(p.paginaActual)"); p.paginaSiguiente(nil); si("PDF: página siguiente", hasta { p.paginaActual == 2 }, "\(p.paginaActual)"); esperar(0.3); si("PDF: la página se dibuja", { if case .pdf(_, let i) = p.contenido, let t = i.tiffRepresentation, let b = NSBitmapImageRep(data: t) { return stride(from: 0, to: b.pixelsWide, by: 4).contains { x in stride(from: 0, to: b.pixelsHigh / 3, by: 4).contains { y in (b.colorAt(x: x, y: y)?.brightnessComponent ?? 1) < 0.3 } } }; return false }()); p.paginaAnterior(nil); si("PDF: página anterior", hasta { p.paginaActual == 1 }, "\(p.paginaActual)")
        si("PDF: el archivo no queda abierto", abiertos().isEmpty, "\(abiertos())")
        ve("cerrado.pdf", "nada:PDF protegido"); ve("codigo.swift", "texto:let saludo"); ve("tipos.ts", "texto:export"); ve("LEEME", "texto:Sin extensión")
        ve("largo.txt", "texto:línea"); if case .texto(let s, _) = p.contenido { si("texto largo: solo el principio", s.utf8.count <= Contenido.topeTexto + 8 && s.hasSuffix("…"), "\(s.utf8.count)") }
        ve("web.html", "texto:<html>"); ve("vacio.txt", "nada:Archivo vacío"); ve("tuberia.txt", "nada"); ve("raro.zzq", "sistema:raro.zzq"); ve("formato.rtf", "sistema:formato.rtf")
        ve("voz.aiff", "medio:voz.aiff") { dato("Duración") != nil }; ve("video.mov", "medio:video.mov") { dato("Duración") == "0:03" && dato("Dimensiones") == "320 × 180" }; esperar(0.5); si("el vídeo no empieza solo", p.descripcion == "medio:video.mov", p.descripcion)
        ve("nube.txt", "nada") { p.enNube }; esperar(0.4); si("nube: no se lee sola y ofrece descargar", p.enNube && p.descripcion == "nada")
        ve("carpeta", "nada") { dato("Contiene") == "2 elementos" }
        v.activo.vista.seleccionar(Set(["foto.png", "documento.pdf", "voz.aiff"].map { carpeta.appendingPathComponent($0).path }), revelar: true); v.activo.seleccionCambio(); si("varios: resumen", hasta { p.elementos.count == 3 && p.info.detalles.count >= 4 } && p.sueltaTodo, "\(p.info.detalles)")
        // Flechas seguidas: no se carga cada archivo.
        elegir(v.activo.visibles.first { !$0.esCarpeta }!.nombre, v); esperar(0.6); let antes = p.cargas; v.activo.enfocar()
        for _ in 0..<12 { let m = v.activo.seleccion.first; v.activo.vista.principal.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function], timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "\u{F701}", charactersIgnoringModifiers: "\u{F701}", isARepeat: true, keyCode: 125)!); if v.activo.seleccion.first == m { break }; esperar(0.03) }
        esperar(0.8); si("al correr con las flechas solo carga el último", p.cargas - antes <= 1 && p.elementos == v.activo.seleccion, "\(p.cargas - antes)")
        // Cambia el contenido en disco y se actualiza.
        elegir("LEEME", v); hasta { p.descripcion.hasPrefix("texto:Sin") }; try! "contenido nuevo".write(to: carpeta.appendingPathComponent("LEEME"), atomically: true, encoding: .utf8); si("si el archivo cambia, se actualiza", hasta { p.descripcion.hasPrefix("texto:contenido nuevo") }, p.descripcion)
        autoreleasepool { elegir("video.mov", v) }; hasta { p.descripcion.hasPrefix("medio:video") }; esperar(0.5); autoreleasepool { v.activo.vista.seleccionar([], revelar: false); v.activo.seleccionCambio() }; si("sin selección suelta el vídeo", hasta { p.sueltaTodo && abiertos().isEmpty }, "\(abiertos())")
        // Ancho
        let a0 = v.tarjetaInfo.frame.width, asa = v.tarjetaInfo.subviews.first { $0 is AsaAncho }!, o = asa.convert(NSPoint(x: 4, y: 200), to: nil)
        func raton(_ t: NSEvent.EventType, _ dx: CGFloat) { NSApp.postEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: o.x + dx, y: o.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!, atStart: false) }
        raton(.leftMouseDown, 0); raton(.leftMouseDragged, -40); raton(.leftMouseDragged, -100); raton(.leftMouseUp, -100); atender(0.3); w.contentView!.layoutSubtreeIfNeeded()
        si("arrastrar el borde lo ensancha", abs(v.tarjetaInfo.frame.width - a0 - 100) < 1.5, "\(a0) → \(v.tarjetaInfo.frame.width)"); si("y lo recuerda", abs((Ajustes.almacen.object(forKey: "anchoInfo") as? Double ?? 0) - Double(a0) - 100) < 1.5 && Ajustes.almacen.bool(forKey: "info"))
        // Dos paneles
        elegir("foto.png", v); hasta { p.descripcion == "imagen" }; let izq = v.activo!; w.setContentSize(NSSize(width: 1400, height: 780)); v.alternarDoble(nil); esperar(0.4); let der = v.activo!
        si("dos paneles: sigue a la vista", v.previaVisible && v.paneles.count == 2); der.ir(carpeta); hasta { der.visibles.count > 12 }; esperar(0.4); elegir("LEEME", v); si("sigue al panel activo", hasta { p.descripcion.hasPrefix("texto:contenido") }, "\(p.descripcion) \(v.activo === der) \(der.seleccion.map(\.nombre)) \(der.pestana.url.lastPathComponent) \(p.elementos.map(\.nombre))"); v.activar(izq); si("y vuelve con el otro", hasta { p.descripcion == "imagen" }, p.descripcion)
        w.setContentSize(NSSize(width: 860, height: 600)); esperar(0.3); si("si no cabe se esconde", !v.previaVisible && v.tarjetaInfo.isHidden && p.sueltaTodo); w.setContentSize(NSSize(width: 1400, height: 780)); esperar(0.3); si("y vuelve al ensanchar", hasta { v.previaVisible && p.descripcion == "imagen" }, p.descripcion)
        v.alternarDoble(nil); esperar(0.3)
        // Columnas
        v.activo.cambiarModo(.columnas); v.activo.ir(Entorno.raiz!); v.activo.ir(carpeta); let c = v.activo.vista as! VistaColumnas; hasta { c.columnas.last?.lista.isEmpty == false }; elegir("foto.png", v)
        si("columnas: última columna y sin panel repetido", hasta { p.superview != nil && c.conPrevia && p.descripcion == "imagen" } && v.tarjetaInfo.isHidden && p.frame.minX >= c.columnas.last!.frame.maxX - 1, "\(p.frame)")
        elegir("carpeta", v); c.cambio(c.columnas[0]); si("columnas: con una carpeta, no", hasta { !c.conPrevia && p.isHidden }); v.activo.cambiarModo(.iconos); v.activo.ir(carpeta); esperar(0.4); hasta { v.activo.visibles.count > 12 }; elegir("foto.png", v); si("de vuelta a iconos, el panel derecho", hasta { !v.tarjetaInfo.isHidden && p.superview === v.tarjetaInfo && !p.isHidden && p.descripcion == "imagen" })
        v.activo.cambiarModo(.columnas); hasta { !(v.activo.vista as! VistaColumnas).columnas.isEmpty }; esperar(0.3); elegir("documento.pdf", v); si("y otra vez en columnas", hasta { c.conPrevia && p.descripcion == "pdf" }, p.descripcion); v.activo.cambiarModo(.lista); hasta { v.activo.visibles.count > 12 }; esperar(0.3)
        // Convive con lo demás
        elegir("foto.png", v); hasta { p.descripcion == "imagen" }; v.abrirSeccion(.papelera); esperar(0.3); si("en Papelera se esconde y suelta el archivo", !v.previaVisible && p.sueltaTodo); v.cerrarSeccion(); si("al volver, vuelve", hasta { v.previaVisible && p.descripcion == "imagen" }, p.descripcion)
        clicEn("codigo.swift", v.activo); espacio(w); let q = QLPreviewPanel.shared()!; si("con el panel abierto, el espacio sigue yendo", hasta { q.isVisible }); q.orderOut(nil); hasta { !q.isVisible }; w.makeKeyAndOrderFront(nil)
        hasta { p.descripcion.hasPrefix("texto") }; clic(p, NSRect(x: p.bounds.midX, y: 80, width: 1, height: 1)); espacio(w); si("y tras hacer clic en la propia vista previa", hasta { q.isVisible }, foco(w)); q.orderOut(nil); hasta { !q.isVisible }; w.makeKeyAndOrderFront(nil)
        elegir("foto.png", v); hasta { p.descripcion == "imagen" }; v.aPapelera(nil); si("borrar lo que se está viendo", hasta { !Disco.existe(carpeta.appendingPathComponent("foto.png")) && p.elementos.isEmpty }, "\(p.elementos.map(\.nombre))"); esperar(0.3); v.deshacer(nil); hasta { Disco.existe(carpeta.appendingPathComponent("foto.png")) }
        tecla(w, 35, "p", [.command, .shift]); si("⇧⌘P lo cierra y suelta todo", hasta { !v.previaVisible && v.tarjetaInfo.isHidden && p.sueltaTodo })
    }

    /// Con un vídeo y un PDF del disco a la vista, expulsarlo tiene que funcionar.
    private static func disco(_ v: Ventana, _ d: URL) {
        Entorno.motor.otrasRaices = [d]; Ajustes.yo.info = true; v.activo.cambiarModo(.lista)
        for n in ["video.mov", "documento.pdf"] { try? FileManager.default.copyItem(at: carpeta.appendingPathComponent(n), to: d.appendingPathComponent("MiArchivos-prueba-" + n)) }
        v.window!.setContentSize(NSSize(width: 1240, height: 780)); esperar(0.5)
        // La navegación de prueba no sale de su carpeta: se le da el archivo directamente.
        func ver(_ n: String) { autoreleasepool { v.previa.poner([Elemento(url: d.appendingPathComponent(n))]) } }
        ver("MiArchivos-prueba-documento.pdf"); si("PDF en el disco", hasta { v.previa.descripcion == "pdf" }, "\(v.previaVisible) \(v.activo.visibles.map(\.nombre)) \(v.activo.pestana.url.path) \(v.previa.elementos.count)"); ver("MiArchivos-prueba-video.mov"); si("vídeo en el disco", hasta { v.previa.descripcion.hasPrefix("medio:") }, v.previa.descripcion); esperar(1)
        let antes = Disco.volumen(d); let t0 = Date(); autoreleasepool { v.expulsar(d) }; si("se expulsa con el vídeo a la vista", hasta(15) { Disco.volumen(d) != antes }); di("     tardó \(Medidor.f(Date().timeIntervalSince(t0))) s")
    }

    /// CPU en reposo con el panel abierto y memoria tras recorrer 200 archivos.
    private static func consumo(_ v: Ventana) {
        let m = Medidor.self, c = carpeta, tipos = ["foto.png", "documento.pdf", "codigo.swift", "largo.txt", "video.mov", "voz.aiff", "formato.rtf", "web.html"], muchos = c.appendingPathComponent("muchos")
        try! FileManager.default.createDirectory(at: muchos, withIntermediateDirectories: true)
        for i in 0..<200 { let t = tipos[i % 8]; try! FileManager.default.copyItem(at: c.appendingPathComponent(t), to: muchos.appendingPathComponent(String(format: "%03d ", i) + t)) }
        v.window!.setContentSize(NSSize(width: 1240, height: 780)); v.activo.cambiarModo(.lista); v.activo.ir(c); hasta { v.activo.visibles.count > 10 }; esperar(1)
        di("memoria con el panel cerrado: \(m.f(m.memoria())) MB"); Ajustes.yo.info = true
        for n in ["foto.png", "documento.pdf", "codigo.swift", "video.mov"] {
            elegir(n, v); esperar(2.5); let a = m.cpu(), t = Date(); esperar(CommandLine.arguments.contains("--solo") ? 0.1 : 6)
            di("reposo con \(n): \(m.f((m.cpu() - a) / Date().timeIntervalSince(t) * 100, 3)) % de un núcleo, \(m.f(m.memoria())) MB")
        }
        if let i = CommandLine.arguments.firstIndex(of: "--solo") { let q = CommandLine.arguments[i + 1]; for x in try! Disco.hijos(muchos) where !x.hasSuffix(q) { try! FileManager.default.removeItem(at: muchos.appendingPathComponent(x)) } }
        v.activo.ir(muchos); hasta { v.activo.visibles.first?.url.deletingLastPathComponent().lastPathComponent == "muchos" }; let base = m.memoria()
        let k = v.previa.cargas; var peor = 0.0
        for (i, e) in v.activo.visibles.enumerated() {
            // Cada paso con su propia limpieza, como en la app en marcha.
            autoreleasepool { let t = Date(), n = v.previa.cargas; elegir(e.nombre, v); hasta(3) { v.previa.cargas > n }; peor = max(peor, Date().timeIntervalSince(t)) }
            if i % 50 == 49 { di("tras \(i + 1): \(m.f(m.memoria())) MB") }
        }
        di("sube \(m.f((m.memoria() - base) / Double(v.activo.visibles.count), 2)) MB por archivo"); si("cargó los 200", v.previa.cargas - k == 200, "\(v.previa.cargas - k)"); di("el que más tardó: \(m.f(peor * 1000, 0)) ms, contando la pausa de \(Int(VistaPrevia.pausa * 1000)) ms")
        esperar(3); di("tras los 200 y 3 s: \(m.f(m.memoria())) MB"); Ajustes.yo.info = false; esperar(3); di("con el panel cerrado: \(m.f(m.memoria())) MB; abiertos: \(abiertos())")
    }
}
