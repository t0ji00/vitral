import AppKit
import Nucleo
import Quartz

/// Pruebas con piezas reales del sistema, siempre con archivos propios de nombre «MiArchivos-prueba-…».
enum PruebaSistema {
    private static var registro: FileHandle!
    private static var mal = 0
    private static var enPapelera: [URL] = []
    private static func di(_ s: String) { registro.write(Data((s + "\n").utf8)) }
    private static func si(_ t: String, _ c: Bool, _ d: @autoclosure () -> String = "") { if !c { mal += 1 }; di((c ? "  OK    " : "  FALLO ") + t + (c ? "" : " " + d())) }
    private static func hasta(_ s: Double = 6, _ f: () -> Bool) -> Bool {
        let t = Date().addingTimeInterval(s)
        while Date() < t { if f() { return true }; RunLoop.current.run(until: Date().addingTimeInterval(0.04)) }
        return f()
    }

    static func empezar(_ v: Ventana, _ app: App, _ salida: String) {
        FileManager.default.createFile(atPath: salida, contents: nil)
        registro = FileHandle(forWritingAtPath: salida)
        // Con temporizador: dentro de un bloque de la cola principal, los avisos asíncronos no llegarían mientras se espera.
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { _ in
            let a = CommandLine.arguments
            if let i = a.firstIndex(of: "--disco"), a.count > i + 1 { disco(v, URL(fileURLWithPath: a[i + 1])) } else { papelera(); vistaRapida(v); enlaces(v, app) }
            di(mal == 0 ? "TODO BIEN" : "\(mal) FALLOS"); di("FIN")
            exit(0)
        }
    }

    /// Envía por la Papelera del sistema y apunta dónde quedó cada cosa, para retirar solo eso.
    private final class Apuntada: Papelera {
        let real = PapeleraSistema()
        func enviar(_ u: URL) throws -> URL { let t = try real.enviar(u); PruebaSistema.enPapelera.append(t); return t }
    }

    private static func papelera() {
        let id = UUID().uuidString.prefix(8), d = Entorno.raiz!.appendingPathComponent("MiArchivos-prueba-\(id)")
        let m = Motor(papelera: Apuntada(), raizPermitida: Entorno.raiz)
        func u(_ n: String) -> URL { d.hijo("MiArchivos-prueba-\(id)-\(n)") }
        func pon(_ x: URL, _ s: String) { try! Data(s.utf8).write(to: x) }
        func lee(_ x: URL) -> String? { try? String(contentsOf: x, encoding: .utf8) }
        try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        pon(u("a.txt"), "uno")
        let r1 = m.enviarAPapelera([u("a.txt")]); si("enviar a la Papelera real", r1.fallos.isEmpty && !Disco.existe(u("a.txt")), "\(r1.fallos)")
        pon(u("a.txt"), "dos")
        let r2 = m.enviarAPapelera([u("a.txt")]); si("otro con el mismo nombre no pisa al primero", r2.fallos.isEmpty && enPapelera.count == 2 && enPapelera[0].path != enPapelera[1].path)
        let v2 = m.deshacer(r2.pasos); si("⌘Z recupera el segundo", v2.fallos.isEmpty && lee(u("a.txt")) == "dos", "\(v2.fallos)")
        let ocupado = m.deshacer(r1.pasos); si("⌘Z del primero con el sitio ocupado: avisa y no pisa", ocupado.fallos.count == 1 && lee(u("a.txt")) == "dos")
        try? FileManager.default.moveItem(at: u("a.txt"), to: u("b.txt"))
        let v1 = m.deshacer(r1.pasos); si("⌘Z recupera el primero", v1.fallos.isEmpty && lee(u("a.txt")) == "uno", "\(v1.fallos)")
        let re = m.deshacer(v1.inversos); si("rehacer", re.fallos.isEmpty && !Disco.existe(u("a.txt")), "\(re.fallos)"); _ = m.deshacer(re.inversos)
        // Reemplazar y deshacer.
        let dd = d.hijo("destino"); try! FileManager.default.createDirectory(at: dd, withIntermediateDirectories: true)
        let x = dd.hijo(u("a.txt").lastPathComponent); pon(x, "viejo")
        let r3 = m.copiar([u("a.txt")], a: dd) { _ in .reemplazar }; si("reemplazar", r3.fallos.isEmpty && lee(x) == "uno", "\(r3.fallos)")
        let v3 = m.deshacer(r3.pasos); si("⌘Z de reemplazar devuelve el anterior", v3.fallos.isEmpty && lee(x) == "viejo", "\(v3.fallos)")
        // Carpeta con tildes y emoji.
        let c = u("carpeta ñ 🎉"); try! FileManager.default.createDirectory(at: c, withIntermediateDirectories: true); pon(c.hijo("é.txt"), "é")
        let r4 = m.enviarAPapelera([c]); let v4 = m.deshacer(r4.pasos); si("carpeta entera, ida y vuelta", v4.fallos.isEmpty && lee(c.hijo("é.txt")) == "é", "\(v4.fallos)")
        // Retira de la Papelera solo lo apuntado, con el prefijo de la prueba.
        var quedan: [String] = []
        for t in enPapelera where Disco.existe(t) && t.lastPathComponent.hasPrefix("MiArchivos-prueba-\(id)") {
            do { try FileManager.default.removeItem(at: t) } catch { quedan.append(t.path) }
        }
        si("la Papelera queda sin restos de la prueba", quedan.isEmpty, "\(quedan)")
        try? FileManager.default.removeItem(at: d)
    }

    private static func vistaRapida(_ v: Ventana) {
        let p = v.activo!, f = Entorno.raiz!.appendingPathComponent("Fotos")
        p.ir(f); _ = hasta { p.visibles.contains { $0.nombre == "Lago.png" } }
        p.vista.seleccionar([f.appendingPathComponent("Lago.png").path], revelar: true); p.enfocar(); v.vistaRapida(nil)
        let q = QLPreviewPanel.shared()!
        func actual() -> String? { q.currentPreviewItem?.previewItemURL?.lastPathComponent }
        si("Vista Rápida se abre con lo seleccionado", hasta { q.isVisible && actual() == "Lago.png" }, "\(q.isVisible) \(String(describing: actual()))")
        p.vista.seleccionar([f.appendingPathComponent("Bosque.png").path], revelar: true); p.seleccionCambio()
        si("cambia al seleccionar otro", hasta { actual() == "Bosque.png" }, "\(String(describing: actual()))")
        v.vistaRapida(nil); si("se cierra", hasta { !q.isVisible })
        // Nada de lo que apunta a internet llega a Vista Rápida. Con un servidor en ese puerto se ve además que nadie pide nada.
        let d = Entorno.raiz!.appendingPathComponent("MiArchivos-prueba-web"), b = "http://127.0.0.1:8796/"
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let img = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><img src=\"\(b)img\"/>hola</body></html>"
        for (n, s) in [("a.html", img), ("b.xhtml", img), ("c.shtml", img), ("d.eml", "Subject: x\nContent-Type: text/html\n\n" + img), ("e.url", "[InternetShortcut]\nURL=\(b)url\n"),
                       ("f.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"200\" height=\"100\"><rect width=\"90\" height=\"90\" fill=\"red\"/><image xlink:href=\"\(b)svg\" width=\"50\" height=\"50\"/></svg>")] { try? Data(s.utf8).write(to: d.appendingPathComponent(n)) }
        try? PropertyListSerialization.data(fromPropertyList: ["URL": b + "webloc"], format: .xml, options: 0).write(to: d.appendingPathComponent("g.webloc"))
        try? PropertyListSerialization.data(fromPropertyList: ["WebMainResource": ["WebResourceData": Data(img.utf8), "WebResourceMIMEType": "text/html", "WebResourceTextEncodingName": "UTF-8", "WebResourceURL": b + "p", "WebResourceFrameName": ""]], format: .binary, options: 0).write(to: d.appendingPathComponent("h.webarchive"))
        symlink("a.html", d.appendingPathComponent("i.png").path)
        p.ir(d); _ = hasta { p.visibles.count == 9 }
        for e in p.visibles.sorted(by: { $0.nombre < $1.nombre }) {
            p.vista.seleccionar([e.url.path], revelar: true); p.enfocar(); v.vistaRapida(nil)
            _ = hasta(3) { q.isVisible && q.currentPreviewItem?.previewItemTitle == e.nombre }
            let u = q.currentPreviewItem?.previewItemURL, s = u.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            si("\(e.nombre): Vista Rápida recibe una copia inofensiva", u?.pathExtension == (e.nombre == "f.svg" ? "png" : "txt") && (e.nombre == "h.webarchive" ? s.hasPrefix("Sin vista previa") : e.nombre == "f.svg" || s.contains("8796")), "\(String(describing: u)) \(s.prefix(60))")
            _ = hasta(1.5) { false }; v.vistaRapida(nil); _ = hasta(3) { !q.isVisible }
        }
        let t = FileManager.default.temporaryDirectory.path; ParaVer.limpiar()
        si("no quedan copias", !((try? FileManager.default.contentsOfDirectory(atPath: t)) ?? []).contains { $0.hasPrefix("vitral-previa-") })
        try? FileManager.default.removeItem(at: d)
    }

    private static func enlaces(_ v: Ventana, _ app: App) {
        func enlace(_ o: String, _ u: URL) -> URL { var c = URLComponents(string: "miarchivos://\(o)")!; c.queryItems = [.init(name: "ruta", value: u.path)]; return c.url! }
        let r = Entorno.raiz!, p = v.activo!, n = p.pestanas.count
        app.atender(enlace("abrir", r.appendingPathComponent("Documentos")))
        si("abrir una carpeta: pestaña nueva en la misma ventana", app.ventanas.count == 1 && p.pestanas.count == n + 1 && p.pestana.url.lastPathComponent == "Documentos")
        app.atender(enlace("abrir", r.appendingPathComponent("Documentos"))); si("repetirlo no abre otra pestaña", p.pestanas.count == n + 1)
        app.atender(enlace("mostrar", r.appendingPathComponent("Documentos/Ideas ✨.md")))
        si("mostrar selecciona el archivo", hasta { p.seleccion.map(\.nombre) == ["Ideas ✨.md"] }, "\(p.seleccion.map(\.nombre))")
        app.atender(enlace("abrir", r.appendingPathComponent("no existe"))); si("si no existe, avisa", hasta { v.window?.attachedSheet != nil })
        if let s = v.window?.attachedSheet { v.window?.endSheet(s) }
        // Lo que mandan las demás apps: carpetas, archivos juntos, paquetes, lo que no existe y lo que macOS no deja leer.
        let docs = r.appendingPathComponent("Documentos"), k = p.pestanas.count
        app.application(NSApp, open: [docs.appendingPathComponent("Ideas ✨.md"), docs.appendingPathComponent("acta final.txt")])
        si("«Mostrar en Finder» de dos archivos: los dos seleccionados, sin abrirlos", hasta { Set(p.seleccion.map(\.nombre)) == ["Ideas ✨.md", "acta final.txt"] } && p.pestanas.count == k && app.ventanas.count == 1, "\(p.seleccion.map(\.nombre)) \(p.pestanas.count)/\(k)")
        let paq = docs.appendingPathComponent("MiArchivos-prueba.app"); try! FileManager.default.createDirectory(at: paq.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        app.application(NSApp, open: [paq]); si("un paquete no se abre como carpeta: se selecciona", hasta { p.seleccion.map(\.nombre) == ["MiArchivos-prueba.app"] } && p.pestana.url.lastPathComponent == "Documentos", "\(p.pestana.url.path) \(p.seleccion.map(\.nombre))")
        try! FileManager.default.removeItem(at: paq)
        let nueva = docs.appendingPathComponent("MiArchivos-prueba-carpeta"); try! FileManager.default.createDirectory(at: nueva, withIntermediateDirectories: true)
        app.application(NSApp, open: [nueva]); si("una carpeta: pestaña nueva", hasta { p.pestana.url.lastPathComponent == nueva.lastPathComponent } && p.pestanas.count == k + 1)
        try! FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: nueva.path); let q = p.pestanas.count
        app.application(NSApp, open: [nueva]); si("si no se puede leer, pasa a Finder y no vuelve", hasta { app.enviadoAFinder == 1 } && { RunLoop.current.run(until: Date() + 2); return app.enviadoAFinder == 1 && p.pestanas.count == q }())
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: nueva.path); p.mostrarEnPestana(docs); try! FileManager.default.removeItem(at: nueva)
        app.application(NSApp, open: [r.appendingPathComponent("no existe")]); si("ruta inexistente: avisa", hasta { v.window?.attachedSheet != nil })
        if let s = v.window?.attachedSheet { v.window?.endSheet(s) }
        // ⌘X y ⌘V como llegan del teclado, por el menú. Solo con el foco en la lista: en un texto usarían el portapapeles de la persona.
        let x = docs.appendingPathComponent("MiArchivos-prueba-corte.txt"), z = r.appendingPathComponent("Descargas/MiArchivos-prueba-corte.txt"); try! Data("corte".utf8).write(to: x)
        let general = NSPasteboard.general.changeCount
        p.mostrarEnPestana(docs, marcar: [x]); si("listo para probar ⌘X", hasta { p.seleccion.map(\.nombre) == [x.lastPathComponent] && v.window?.attachedSheet == nil && NSApp.isActive }, "\(p.seleccion.map(\.nombre)) hoja \(v.window?.attachedSheet != nil) activa \(NSApp.isActive)"); p.enfocar()
        if let w = v.window, w.isKeyWindow, !(w.firstResponder is NSTextView) {
            PruebaVista.tecla(w, 7, "x", .command); si("⌘X corta sin tocar el archivo", hasta { Corte.yo.contiene(p.seleccion.first?.url ?? x) } && Disco.existe(x), "sel \(p.seleccion.map(\.url.path)) puede \(Corte.sePuede(x)) hoja \(w.attachedSheet != nil) resp \(String(describing: w.firstResponder)) clave \(NSApp.keyWindow === w) activa \(NSApp.isActive) cortado \(Corte.yo.urls)")
            p.mostrarEnPestana(z.deletingLastPathComponent()); hasta { p.pestana.url.lastPathComponent == "Descargas" }; p.enfocar()
            PruebaVista.tecla(w, 9, "v", .command); si("⌘V lo mueve", hasta { Disco.existe(z) && !Disco.existe(x) }); RunLoop.current.run(until: Date() + 0.5)
        } else { si("ventana con foco para probar ⌘X", false) }
        si("el portapapeles de la persona no cambia", NSPasteboard.general.changeCount == general)
        for q in [x, z] where Disco.existe(q) { try? FileManager.default.removeItem(at: q) }
        let m = app.applicationDockMenu(NSApp); si("menú del icono con recientes", (m?.numberOfItems ?? 0) >= 4 && m!.items.contains { $0.title == "Documentos" }, "\(m?.items.map(\.title) ?? [])")
        let pb = NSPasteboard.withUniqueName(); pb.clearContents(); pb.writeObjects([r.appendingPathComponent("Descargas") as NSURL])
        var e: NSString?; app.abrirServicio(pb, userData: "", error: &e); si("servicio «Abrir en…»", hasta { p.pestana.url.lastPathComponent == "Descargas" })
    }

    private static func disco(_ v: Ventana, _ d: URL) {
        Entorno.motor.otrasRaices = [d]
        let u = Entorno.raiz!.appendingPathComponent("MiArchivos-prueba-\(getpid()).txt"); try! Data("hola".utf8).write(to: u)
        Corte.yo.cortar([u]); v.activo.ir(u.deletingLastPathComponent()); let en = NSMenuItem(); en.representedObject = d; v.pegarDentro(en)
        si("cortar y pegar en otro disco gasta el corte", Corte.yo.urls.isEmpty)
        si("mover a otro disco avisa de que el original está en la Papelera", hasta { Operaciones.yo.aviso?.texto.contains("Papelera") == true } && !Disco.existe(u) && Disco.existe(d.appendingPathComponent(u.lastPathComponent)), "\(String(describing: Operaciones.yo.aviso))")
        let antes = Disco.volumen(d)
        v.expulsar(d); si("expulsar un disco", hasta(15) { Disco.volumen(d) != antes })
    }
}
