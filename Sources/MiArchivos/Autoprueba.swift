import AppKit
import Nucleo

/// Maneja la ventana real fuera de pantalla con teclas, menús y arrastres simulados, solo en la carpeta de pruebas.
/// No usa el portapapeles general ni mueve el cursor.
enum Autoprueba {
    static var bien = 0, mal = 0
    static func si(_ t: String, _ c: Bool, _ d: @autoclosure () -> String = "") { if c { bien += 1; print("  OK    \(t)") } else { mal += 1; print("  FALLO \(t) \(d())") } }
    static func esperar(_ s: Double = 0.5) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
    @discardableResult static func hasta(_ s: Double = 5, _ f: () -> Bool) -> Bool {
        let t = Date().addingTimeInterval(s)
        while Date() < t { if f() { return true }; esperar(0.03) }
        return f()
    }

    final class Arrastre: NSObject, NSDraggingInfo {
        let p = NSPasteboard.withUniqueName(), m: NSDragOperation, w: NSWindow, punto: NSPoint
        init(_ u: [URL], _ m: NSDragOperation, _ w: NSWindow, _ q: NSPoint = .zero) { self.m = m; self.w = w; punto = q; super.init(); p.clearContents(); p.writeObjects(u as [NSURL]) }
        var draggingDestinationWindow: NSWindow? { w }
        var draggingSourceOperationMask: NSDragOperation { m }
        var draggingLocation: NSPoint { punto }
        var draggedImageLocation: NSPoint { punto }
        var draggedImage: NSImage? { nil }
        var draggingPasteboard: NSPasteboard { p }
        var draggingSource: Any? { nil }
        var draggingSequenceNumber: Int { 1 }
        func slideDraggedImage(to: NSPoint) {}
        var draggingFormation: NSDraggingFormation = .default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions = [], for: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
        var springLoadingHighlight: NSSpringLoadingHighlight { .none }
        func resetSpringLoading() {}
    }

    /// Papelera y Aplicaciones, con apps, Biblioteca y Papelera inventadas.
    private static func secciones(_ v: Ventana, hoja: (String) -> Bool, menu: (String) -> Bool) {
        let fm = FileManager.default, r = Entorno.raiz!
        func u(_ p: String) -> URL { Inventado.u(p) }
        func quitar() { for c in Inventado.carpetas + ["Prueba papelera"] { try? fm.removeItem(at: u(c)) } }
        quitar(); defer { quitar() }
        // Papelera
        for n in ["uno.txt", "dos.txt", "tres.txt"] { Inventado.escribe("Prueba papelera/a/" + n, 3) }; Inventado.escribe("Prueba papelera/b/perdido.txt", 1); Inventado.escribe("Prueba papelera/c/x.txt", 7)
        Inventado.escribe(".papelera/otra/Ajeno.txt", 2)
        v.cerrarSeccion(); v.activo.cambiarModo(.lista); v.activo.ir(u("Prueba papelera/a")); hasta { v.activo.visibles.count == 3 }
        v.enviarAPapelera([u("Prueba papelera/a/uno.txt"), u("Prueba papelera/a/dos.txt"), u("Prueba papelera/b/perdido.txt"), u("Prueba papelera/c")]); esperar(0.6)
        v.activo.vista.seleccionar([u("Prueba papelera/a/tres.txt").path], revelar: true)
        v.verPapelera(nil); si("Cortar, desactivado en la Papelera", !menu("Cortar"))
        guard let s = v.seccion as? SeccionPapelera else { si("abre la Papelera", false); return }
        si("Papelera: lista lo enviado y lo ajeno", hasta { s.nombres == ["Ajeno.txt", "c", "dos.txt", "perdido.txt", "uno.txt"] }, "\(s.nombres)")
        si("Papelera: suma las carpetas", hasta { s.estado.stringValue == "5 elementos · 16 KB" }, s.estado.stringValue)
        si("con la Papelera a la vista, los menús no tocan el panel oculto", !menu("Mover a la Papelera") && !menu("Renombrar") && !menu("Comprimir") && Disco.existe(u("Prueba papelera/a/tres.txt")))
        s.buscar("DÓS"); si("Papelera: buscar", s.nombres == ["dos.txt"]); s.buscar("")
        s.seleccionar(["uno.txt"]); s.restaurar(); si("restaura en su sitio", hasta { Disco.existe(u("Prueba papelera/a/uno.txt")) && !s.nombres.contains("uno.txt") })
        esperar(0.3); si("⌘Z lo devuelve a la Papelera", menu("Deshacer") && hasta { !Disco.existe(u("Prueba papelera/a/uno.txt")) && s.nombres.contains("uno.txt") }, "\(s.nombres)")
        Inventado.escribe("Prueba papelera/a/uno.txt", 9); esperar(0.3); s.seleccionar(["uno.txt"]); s.restaurar(); si("si el sitio está ocupado, pregunta", hoja("Cancelar") && s.nombres.contains("uno.txt")); esperar(0.4)
        try! fm.removeItem(at: u("Prueba papelera/b")); var preguntas: [String] = []; s.elegir = { t, f in preguntas.append(t); f(u("Prueba papelera/a")) }
        s.seleccionar(["perdido.txt"]); s.restaurar(); si("carpeta desaparecida: pregunta dónde", hasta { Disco.existe(u("Prueba papelera/a/perdido.txt")) } && preguntas.first?.contains("ya no existe") == true, "\(preguntas)"); hasta { !s.nombres.contains("perdido.txt") }
        s.seleccionar(["Ajeno.txt"]); s.elegir = { t, f in preguntas.append(t); f(nil) }; s.restaurar(); esperar(0.3); si("sin origen: pregunta, y cancelar no hace nada", preguntas.last?.contains("No se sabe") == true && s.nombres.contains("Ajeno.txt"))
        let t = s.tabla, fuera = Arrastre([u("Prueba papelera/a/tres.txt")], [.move, .generic], v.window!)
        si("soltar sobre la Papelera", s.tableView(t, validateDrop: fuera, proposedRow: 0, proposedDropOperation: .on) != [] && s.tableView(t, acceptDrop: fuera, row: -1, dropOperation: .on) && hasta { s.nombres.contains("tres.txt") })
        let pb = NSPasteboard.withUniqueName(); pb.clearContents(); s.seleccionar(["dos.txt"]); if let x = s.tableView(t, pasteboardWriterForRow: t.selectedRow) { pb.writeObjects([x]) }
        let de = pb.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []; v.transferir(de, a: u("Prueba papelera/a"), mover: true); si("arrastrar fuera la saca", hasta { Disco.existe(u("Prueba papelera/a/dos.txt")) && !s.nombres.contains("dos.txt") }, "\(de)")
        // Borrado permanente: la única puerta es la hoja, y ni Intro ni Esc borran.
        func intro() { let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: v.window!.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!; if !v.window!.performKeyEquivalent(with: e) { v.window!.firstResponder?.keyDown(with: e) } }
        let n = s.nombres; s.vaciar(); si("vaciar pide confirmación", v.modal != nil && s.nombres == n); esperar(0.3); intro(); esperar(0.4); si("Intro no borra nada", s.nombres == n && (try? AccesoPapelera.fuente().listar().count) == n.count, "\(v.modal == nil)")
        v.cerrarModal(); s.vaciar(); v.modal?.cancelOperation(nil); esperar(0.3); si("Esc tampoco", v.modal == nil && s.nombres == n)
        si("ningún menú vacía sin preguntar", !NSApp.mainMenu!.items.contains { $0.submenu!.items.contains { $0.title.contains("Vaciar") || $0.title.contains("definitiv") } })
        v.presentar(HojaConfirmar(titulo: "", cifra: "", nota: nil, boton: "", hacer: {}, cancelar: {})); v.cerrarModal()
        s.confirmarParaPruebas(["uno.txt"]); si("eliminar uno: solo ese", hasta { !s.nombres.contains("uno.txt") } && s.nombres.count == n.count - 1, "\(s.nombres)")
        s.confirmarParaPruebas(nil); si("vaciar", hasta { s.nombres.isEmpty && (try? AccesoPapelera.fuente().listar().isEmpty) == true } && Disco.existe(u("Prueba papelera/a/dos.txt")), "\(s.nombres)")
        // Sin permiso
        for e in [AccesoPapelera.Estado.porPedir, .negado, .sinFinder] {
            AccesoPapelera.simulado = e; Inventado.escribe("Prueba papelera/a/mio.txt"); Inventado.escribe(".papelera/otra/Ajeno.txt"); v.enviarAPapelera([u("Prueba papelera/a/mio.txt")]); esperar(0.5); s.recargar()
            si("acceso \(e): enseña lo enviado desde aquí y no deja vaciar", hasta { s.nombres == ["mio.txt"] } && !s.franja.isHidden && s.limitada && { s.vaciar(); return v.modal == nil }(), "\(s.nombres)")
            s.seleccionar(["mio.txt"]); s.restaurar(); si("acceso \(e): restaura lo propio", hasta { Disco.existe(u("Prueba papelera/a/mio.txt")) }); hasta { s.nombres.isEmpty }
        }
        AccesoPapelera.simulado = nil

        // Aplicaciones
        Inventado.apps(); v.verAplicaciones(nil)
        guard let a = v.seccion as? SeccionApps else { si("abre Aplicaciones", false); return }
        si("lista las apps", hasta { a.nombres.count == 8 }, "\(a.nombres)")
        a.seleccionar("Reloj"); a.desinstalar(); si("una app de macOS se niega y lo explica", hoja("Aceptar") && Disco.existe(u("Aplicaciones/Reloj.app")))
        a.seleccionar("Túnel seguro"); a.desinstalar(); si("con extensión del sistema, también", hoja("Aceptar") && Disco.existe(u("Aplicaciones/Túnel seguro.app")))
        a.seleccionar("Bitácora"); a.desinstalar(); si("antes de desinstalar enseña la lista", hasta { v.modal != nil } && Disco.existe(u("Aplicaciones/Bitácora.app")))
        v.cerrarModal(); si("cancelar no toca nada", Disco.existe(u("Biblioteca/Caches/com.lumen.bitacora")))
        let d = Entorno.desinstalador, todas = d.instaladas(), b = todas.first { $0.nombre == "Bitácora" }!, m = ModeloDesinstalar(b, 1, d.restos(b, entre: todas))
        si("marca lo seguro y deja sin marcar lo dudoso", m.elegidos.count == 8 && m.restos.count == 11, "\(m.elegidos.map(\.url.lastPathComponent)) \(m.restos.count)")
        v.desinstalar(b, m.elegidos); si("mueve la app y sus archivos", hasta { !Disco.existe(u("Aplicaciones/Bitácora.app")) && !Disco.existe(u("Biblioteca/Caches/com.lumen.bitacora")) && !a.nombres.contains("Bitácora") })
        si("no toca los de la app parecida ni los dudosos", Disco.existe(u("Biblioteca/Application Support/com.lumen.bitacora.pro/diario.db")) && Disco.existe(u("Biblioteca/Application Support/Bitácora")) && Disco.existe(u("Aplicaciones/Bitácora Pro.app")))
        esperar(0.3); si("⌘Z la reinstala entera", menu("Deshacer") && hasta { Disco.existe(u("Aplicaciones/Bitácora.app/Contents/Info.plist")) && Disco.existe(u("Biblioteca/LaunchAgents/com.lumen.bitacora.plist")) && a.nombres.contains("Bitácora") })
        // Con la app abierta: se pide un cierre normal y, si se niega, no se toca nada.
        func orden(_ x: String, _ a: [String]) { let p = Process(); p.executableURL = URL(fileURLWithPath: x); p.arguments = a; p.standardError = FileHandle.nullDevice; try? p.run(); p.waitUntilExit() }
        for (n, guion) in [("Dócil", "on run\nend run"), ("Terca", "on run\nend run\non quit\nend quit")] {
            let x = u("Aplicaciones/\(n).app"); orden("/usr/bin/osacompile", ["-s", "-o", x.path, "-e", guion])
            let i = x.appendingPathComponent("Contents/Info.plist"), id = "prueba.miarchivos.\(n == "Terca" ? "terca" : "docil")"
            orden("/usr/bin/plutil", ["-replace", "CFBundleIdentifier", "-string", id, i.path]); orden("/usr/bin/plutil", ["-replace", "LSUIElement", "-bool", "true", i.path]); orden("/usr/bin/codesign", ["--force", "-s", "-", x.path])
            let p = Process(); p.executableURL = x.appendingPathComponent("Contents/MacOS/applet"); try? p.run()
            si("\(n): se ve que está abierta", hasta { AppsAbiertas.de(x).count == 1 }); esperar(0.8)
            guard let a = d.app(x) else { si("\(n): se reconoce", false); continue }
            v.desinstalar(a, []); esperar(0.3); si("\(n): avisa de que está abierta", p.isRunning && Disco.existe(x))
            AppsAbiertas.espera = n == "Terca" ? 1.5 : 10
            if n == "Dócil" { _ = hoja("Cerrar y continuar"); si("Dócil: se cierra sola y se desinstala", hasta(12) { !p.isRunning && !Disco.existe(x) }) }
            else { _ = hoja("Cerrar y continuar"); esperar(2.2); si("Terca: sigue abierta e intacta, y se explica", p.isRunning && Disco.existe(x) && hoja("Aceptar")); p.terminate(); p.waitUntilExit() }
            orden("/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister", ["-u", x.path])
            try? fm.removeItem(at: x)
        }
        v.cerrarSeccion(); v.activo.ir(u("Aplicaciones")); hasta { v.activo.visibles.count == 8 }; v.activo.vista.seleccionar([u("Aplicaciones/Acuarela.app").path], revelar: true)
        si("«Desinstalar…» en el menú de una app", v.menuContextual(v.activo).items.contains { $0.title == "Desinstalar…" }); v.activo.ir(r.appendingPathComponent("Fotos")); esperar(0.4); v.activo.vista.seleccionar([r.appendingPathComponent("Fotos/Lago.png").path], revelar: true); si("y no en otros archivos", !v.menuContextual(v.activo).items.contains { $0.title == "Desinstalar…" })
        si("al volver, los paneles siguen como estaban", v.seccion == nil && !v.activo.isHidden && !v.activo.visibles.isEmpty)
    }

    static func hacer() -> Int32 {
        let fm = FileManager.default, d = Entorno.raiz!.appendingPathComponent("Autoprueba-\(getpid())")
        func u(_ p: String) -> URL { d.appendingPathComponent(p) }
        func hay(_ p: String) -> Bool { Disco.existe(u(p)) }
        func lee(_ p: String) -> String? { try? String(contentsOf: u(p), encoding: .utf8) }
        for c in ["A/sub", "B"] { try! fm.createDirectory(at: u(c), withIntermediateDirectories: true) }
        for n in ["uno.txt", "dos.txt", "tres.txt"] { try! n.write(to: u("A/" + n), atomically: true, encoding: .utf8) }
        defer { try? fm.removeItem(at: d) }

        Ajustes.almacen.set("iconos", forKey: "modo")
        NSApp.mainMenu = App.menu()
        let v = Ventana(u("A")), w = v.window!
        w.setFrameOrigin(NSPoint(x: -6000, y: -6000)); w.orderBack(nil)
        var p: Panel { v.activo }
        func tecla(_ c: UInt16, _ s: String, _ m: NSEvent.ModifierFlags = []) {
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: c)!
            w.firstResponder?.keyDown(with: e)
        }
        /// Busca la orden en el menú, comprueba que esté activa y la ejecuta en la ventana.
        @discardableResult func menu(_ t: String) -> Bool {
            for g in NSApp.mainMenu!.items { for i in g.submenu!.items where i.title.hasPrefix(t) { guard v.responds(to: i.action), v.validateMenuItem(i) else { return false }; v.perform(i.action, with: i); return true } }
            return false
        }
        func marcar(_ n: String...) { p.vista.seleccionar(Set(n.map { p.pestana.url.appendingPathComponent($0).path }), revelar: true) }
        func nombres() -> Set<String> { Set(p.visibles.map(\.nombre)) }
        func hoja(_ boton: String, demas: Bool = false) -> Bool {
            guard hasta(3, { w.attachedSheet != nil }), let s = w.attachedSheet else { return false }
            func b(_ x: NSView) -> [NSButton] { ((x as? NSButton).map { [$0] } ?? []) + x.subviews.flatMap(b) }
            let todos = b(s.contentView!)
            if demas { todos.first { $0.title.hasPrefix("Hacer lo mismo") }?.performClick(nil) }
            guard let k = todos.first(where: { $0.title == boton }) else { return false }
            k.performClick(nil); return hasta(3) { w.attachedSheet == nil }
        }

        hasta { p.visibles.count == 4 }
        si("abre la carpeta", p.visibles.count == 4, "\(nombres())")
        for m in ModoVista.allCases {
            p.cambiarModo(m); esperar(0.6); p.enfocar()
            marcar("dos.txt")
            si("\(m.rawValue): seleccionar", p.seleccion.map(\.nombre) == ["dos.txt"], "\(p.seleccion.map(\.nombre))")
            m == .iconos ? tecla(124, "\u{F703}") : tecla(125, "\u{F701}"); esperar(0.1)
            si("\(m.rawValue): la flecha pasa al siguiente", p.seleccion.map(\.nombre) == ["tres.txt"], "\(p.seleccion.map(\.nombre))")
            marcar("dos.txt"); tecla(36, "\r"); esperar(0.3)
            let ed = w.firstResponder as? NSTextView
            si("\(m.rawValue): Intro edita el nombre sin la extensión", ed?.selectedRange() == NSRange(location: 0, length: 3), "\(String(describing: w.firstResponder))")
            ed?.insertText("dós-\(m.rawValue)", replacementRange: NSRange(location: 0, length: 3)); ed?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            si("\(m.rawValue): renombra", hasta { hay("A/dós-\(m.rawValue).txt") && !hay("A/dos.txt") })
            esperar(0.6); si("\(m.rawValue): ⌘Z desde el menú", menu("Deshacer") && hasta { hay("A/dos.txt") })
            esperar(0.6)
        }
        p.cambiarModo(.lista); esperar(0.5)
        marcar("uno.txt"); si("Papelera", menu("Mover a la Papelera") && hasta { !hay("A/uno.txt") }); hasta { !nombres().contains("uno.txt") }
        si("deshacer Papelera", menu("Deshacer") && NSApp.mainMenu!.items[2].submenu!.items[0].title == "Deshacer mover a la Papelera" && hasta { lee("A/uno.txt") == "uno.txt" }); hasta { nombres().contains("uno.txt") }
        si("rehacer", menu("Rehacer") && hasta { !hay("A/uno.txt") }); esperar(0.3); _ = menu("Deshacer"); hasta { nombres().contains("uno.txt") }; esperar(0.3)
        si("carpeta nueva, editando su nombre", menu("Carpeta nueva") && hasta { w.firstResponder is NSTextView } && hay("A/carpeta sin título"), "\(String(describing: w.firstResponder))")
        si("con un nombre en edición, «Mover a la Papelera» se desactiva", !menu("Mover a la Papelera"))
        (w.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:))); esperar(0.5)
        si("Esc deja el nombre", hay("A/carpeta sin título"))

        // Dos paneles y arrastre.
        _ = menu("Dos paneles"); p.ir(u("B")); esperar(0.8)
        let a = v.paneles[0], b = v.paneles[1]
        si("dos paneles", v.paneles.count == 2 && v.activo === b && a.pestana.url.path == u("A").path)
        let todas: NSDragOperation = [.copy, .move, .generic]
        si("arrastrar en el mismo disco mueve; con ⌥ copia; a su carpeta, nada", b.operacion(Arrastre([u("A/uno.txt")], todas, w), u("B")) == .move && b.operacion(Arrastre([u("A/uno.txt")], .copy, w), u("B")) == .copy && a.operacion(Arrastre([u("A/uno.txt")], todas, w), u("A")) == [])
        si("soltar copia", b.soltar(Arrastre([u("A/uno.txt"), u("A/dos.txt")], .copy, w), u("B")) && hasta { lee("B/uno.txt") != nil && lee("B/dos.txt") != nil } && hay("A/uno.txt"))
        hasta { b.visibles.count == 2 }; esperar(0.3)
        si("la vista se actualiza y marca lo nuevo", b.visibles.count == 2 && b.seleccion.count == 2, "\(b.visibles.count) \(b.seleccion.count)")
        try! "cambiado".write(to: u("A/uno.txt"), atomically: true, encoding: .utf8)
        _ = b.soltar(Arrastre([u("A/uno.txt")], .copy, w), u("B")); si("repetido: pregunta y Omitir respeta", hoja("Omitir") && lee("B/uno.txt") == "uno.txt")
        _ = b.soltar(Arrastre([u("A/uno.txt")], .copy, w), u("B")); si("repetido: Conservar ambos", hoja("Conservar ambos") && hasta { lee("B/uno 2.txt") == "cambiado" } && lee("B/uno.txt") == "uno.txt")
        _ = b.soltar(Arrastre([u("A/uno.txt")], .copy, w), u("B")); si("repetido: Reemplazar", hoja("Reemplazar") && hasta { lee("B/uno.txt") == "cambiado" })
        esperar(0.4); si("deshacer Reemplazar devuelve el anterior", menu("Deshacer") && hasta { lee("B/uno.txt") == "uno.txt" }); esperar(0.4)
        _ = b.soltar(Arrastre([u("A/uno.txt"), u("A/dos.txt")], .copy, w), u("B")); si("repetidos: «Hacer lo mismo con los demás»", hoja("Omitir", demas: true) && !hasta(0.6) { w.attachedSheet != nil })
        _ = b.soltar(Arrastre([u("A/uno.txt")], todas, w), u("B")); si("repetido: Cancelar", hoja("Cancelar") && lee("A/uno.txt") == "cambiado" && lee("B/uno.txt") == "uno.txt")
        v.activar(a); esperar(0.2); marcar("tres.txt"); let al = NSMenuItem(); al.tag = 1; v.alOtroPanel(al); si("mover al otro panel", hasta { hay("B/tres.txt") && !hay("A/tres.txt") })
        esperar(0.4); si("deshacer mover", menu("Deshacer") && hasta { hay("A/tres.txt") }); esperar(0.4)

        // Cambios de fuera, comprimir, pestañas, búsqueda.
        try! "x".write(to: u("A/de fuera.txt"), atomically: true, encoding: .utf8)
        si("ve los archivos que crea otra app", hasta(4) { a.visibles.contains { $0.nombre == "de fuera.txt" } })
        esperar(0.5); marcar("uno.txt", "sub"); si("comprimir", menu("Comprimir") && hasta { hay("A/Archivo.zip") }); hasta { nombres().contains("Archivo.zip") }; esperar(0.4)
        marcar("Archivo.zip"); si("descomprimir", menu("Descomprimir") && hasta { hay("A/Archivo/uno.txt") && hay("A/Archivo/sub") }); esperar(0.5)
        marcar("dos.txt"); si("duplicar", menu("Duplicar") && hasta { hay("A/dos copia.txt") }); esperar(0.5)
        marcar("sub"); si("⌘↓ entra", menu("Abrir") && p.pestana.url.lastPathComponent == "sub"); esperar(0.4)
        si("⌘↑ sube y marca de dónde vienes", menu("Carpeta contenedora") && hasta { p.seleccion.map(\.nombre) == ["sub"] }, "\(p.seleccion.map(\.nombre))")
        si("atrás y adelante", menu("Atrás") && p.pestana.url.lastPathComponent == "sub" && menu("Adelante") && p.pestana.url.lastPathComponent == "A"); esperar(0.4)
        _ = menu("Pestaña nueva"); p.ir(u("B")); esperar(0.3); si("pestañas independientes", p.pestanas.count == 2 && p.pestana.url.lastPathComponent == "B")
        _ = menu("Pestaña anterior"); si("cambiar de pestaña", p.pestana.url.lastPathComponent == "A"); _ = menu("Cerrar pestaña"); si("cerrar pestaña", p.pestanas.count == 1 && p.pestana.url.lastPathComponent == "B"); esperar(0.4)
        for m in ModoVista.allCases { p.cambiarModo(m); esperar(0.3); p.buscar("DÓS"); esperar(0.4); let n = p.visibles.map(\.nombre); p.buscar(""); esperar(0.4); si("buscar en la carpeta desde \(m.rawValue)", n == ["dos.txt"], "\(n)") }
        p.ir(u("A")); p.cambiarModo(.lista); esperar(0.5); p.buscar("dos copía"); si("buscar sin importar tildes", hasta { p.visibles.map(\.nombre) == ["dos copia.txt"] }); p.buscar(""); esperar(0.4)
        // Renombrar en lote desde la selección múltiple.
        marcar("uno.txt", "dos.txt"); si("con varios, Renombrar abre la hoja y bloquea el resto", menu("Renombrar") && v.modal != nil && !menu("Mover a la Papelera")); v.cerrarModal()
        si("no sale de la carpeta de pruebas", { p.ir(URL(fileURLWithPath: "/private/tmp")); return p.pestana.url.path.hasPrefix(Entorno.raiz!.path) }())
        // Spotlight, con archivos ya indexados.
        p.ir(Entorno.raiz!.appendingPathComponent("Escritorio")); esperar(0.3); p.pestana.todo = true; p.buscar("portada"); si("Spotlight por nombre", hasta(8) { p.visibles.contains { $0.nombre == "Portada.png" } }, "\(p.visibles.map(\.nombre))")
        p.verEtiqueta("Azul"); si("Spotlight por etiqueta", hasta(8) { Set(p.visibles.map(\.nombre)).isSuperset(of: ["Bosque.png", "Web Acme"]) }, "\(p.visibles.map(\.nombre))")
        // Recordar la ventana, el aviso de recientes, los enlaces y los archivos que solo están en la nube.
        let g = v.guardable, copia = PropertyListSerialization.propertyList(g, isValidFor: .binary) ? Ventana(guardada: g) : nil
        si("guardar y recuperar paneles, pestañas y vista", copia.map { NSDictionary(dictionary: $0.guardable).isEqual(to: g) } ?? false, "\(g) / \(String(describing: copia?.guardable))")
        si("un estado dañado abre la carpeta de inicio", Ventana(guardada: ["paneles": [["pestanas": [["ruta": 3]]], [:]], "activo": 9, "marco": "x"]).activo.pestana.url.path == Entorno.inicio.path)
        si("carpetas recientes: sin repetir y como mucho 10", !Ajustes.yo.recientes.isEmpty && Ajustes.yo.recientes.count <= 10 && Set(Ajustes.yo.recientes.map(\.path)).count == Ajustes.yo.recientes.count)
        // El medidor de arrastre: una ventana que sigue al ratón no da saltos; una que se va y vuelve, dos.
        func arrastre(_ salto: Bool) -> String {
            PruebaMover.resumir((0..<200).map { i in let x = CGFloat(i * 8); return .init(t: Double(i) * 0.004, raton: NSPoint(x: x + 300, y: 20), marco: CGRect(x: x + (salto && i == 100 ? 400 : 0), y: 5, width: 900, height: 600), pulsado: true) }, 1, 1, 0, [])
        }
        si("medidor: sigue al ratón", arrastre(false).contains("peor 0 pt; saltos 0"), arrastre(false)); si("medidor: ve un salto", arrastre(true).contains("saltos 2"), arrastre(true))
        func en(_ s: String) -> App.Peticion { App.interpretar(URL(string: s)!) }
        si("enlaces válidos", en("miarchivos://abrir?ruta=/a%20b/%C3%B1") == .abrir("/a b/ñ") && en("miarchivos://mostrar?ruta=/a/../b%26c.txt") == .mostrar("/b&c.txt"))
        for m in ["miarchivos://borrar?ruta=/a", "miarchivos://abrir?ruta=a/b", "miarchivos://abrir", "miarchivos://abrir?ruta=/a&ruta=/b", "miarchivos://abrir/x?ruta=/a", "miarchivos://abrir?ruta=/net/servidor", "miarchivos://abrir?ruta=/x/../NET/servidor", "miarchivos://abrir?ruta=/\(String(repeating: "a", count: 1100))", "miarchivos://abrir?ruta=/a%00b", "file:///a", "miarchivos://abrir?ruta=~/x"] { si("rechaza \(m)", en(m) == .mala) }
        si("reconoce la marca de archivo solo en la nube", Elemento.sinDatos(0x4000_0020) && !Elemento.sinDatos(0x20))
        let foto = Entorno.raiz!.appendingPathComponent("Fotos/Lago.png")
        si("un archivo local sí pide miniatura", Iconos.yo.pedir(Elemento(url: foto), 33, escala: 1) { _ in } != nil)
        Elemento.simularNube = { _ in true }; si("un archivo solo en la nube no", Iconos.yo.pedir(Elemento(url: foto), 33, escala: 1) { _ in } == nil); Elemento.simularNube = nil
        // Cortar y pegar, con un portapapeles propio.
        let c = Corte.yo, tb = Corte.tablon
        func atenuados() -> Set<String> {
            func b(_ x: NSView) -> [String] { ((x as? CeldaNombre).map { $0.alphaValue < 0.9 ? [$0.icono.elemento?.nombre ?? ""] : [] } ?? []) + x.subviews.flatMap(b) }
            let i = (p.vista as? VistaIconos)?.col.visibleItems().filter { $0.view.alphaValue < 0.9 }.compactMap { ($0 as? CeldaIcono)?.icono.elemento?.nombre } ?? []
            return Set(b(p.vista) + i)
        }
        func ver(_ n: String, _ q: String...) { p.verEtiqueta("Azul"); p.ir(u(n)); hasta { nombres().isSuperset(of: q) }; esperar(0.2) }
        for x in ["C/uno.txt", "C/dos.txt", "C/tres.txt", "C/caja/dentro.txt", "D/dos.txt", "E/otro.txt"] { try! fm.createDirectory(at: u(x).deletingLastPathComponent(), withIntermediateDirectories: true); try! ("de " + x).write(to: u(x), atomically: true, encoding: .utf8) }
        try! fm.createSymbolicLink(at: u("C/enlace"), withDestinationURL: u("E/otro.txt"))
        si("portapapeles de prueba propio", tb.name != .general)
        for m in ModoVista.allCases {
            p.cambiarModo(m); ver("C", "uno.txt", "tres.txt"); p.enfocar(); marcar("uno.txt"); _ = menu("Cortar"); esperar(0.1)
            si("\(m.rawValue): cortar atenúa y no toca nada", atenuados() == ["uno.txt"] && hay("C/uno.txt"), "\(atenuados())")
            tecla(53, "\u{1b}"); si("\(m.rawValue): Esc lo anula", c.urls.isEmpty && atenuados().isEmpty && !menu("Pegar"), "\(atenuados())")
        }
        p.cambiarModo(.lista); ver("C", "uno.txt"); marcar("uno.txt"); _ = menu("Cortar")
        si("en el portapapeles va una copia normal", (tb.readObjects(forClasses: [NSURL.self]) as? [URL])?.map(\.lastPathComponent) == ["uno.txt"])
        let v2 = Ventana(u("C")); v2.window!.setFrameOrigin(NSPoint(x: -6000, y: -6000)); v2.window!.orderBack(nil); hasta { !v2.activo.visibles.isEmpty }; v2.activo.cambiarModo(.lista); esperar(0.5)
        func ate2(_ x: NSView) -> Int { ((x as? CeldaNombre)?.alphaValue ?? 1 < 0.9 ? 1 : 0) + x.subviews.reduce(0) { $0 + ate2($1) } }
        si("se ve atenuado en otra ventana", hasta { ate2(v2.window!.contentView!) == 1 })
        _ = menu("Pegar"); esperar(0.3); si("pegar en la misma carpeta no hace nada", c.urls.count == 1 && hay("C/uno.txt") && !hay("C/uno copia.txt") && !hay("C/uno 2.txt"))
        tb.clearContents(); tb.setString("de otra app", forType: .string); si("si otra app cambia el portapapeles, se anula", hasta { c.urls.isEmpty && ate2(v2.window!.contentView!) == 0 }); v2.window!.orderOut(nil)
        marcar("uno.txt"); _ = menu("Cortar"); marcar("tres.txt"); _ = menu("Copiar"); si("copiar otra cosa lo anula", c.urls.isEmpty && atenuados().isEmpty)
        ver("D", "dos.txt"); _ = menu("Pegar"); si("⌘C y ⌘V siguen copiando", hasta { hay("D/tres.txt") } && hay("C/tres.txt")); esperar(0.4); _ = menu("Deshacer"); hasta { !hay("D/tres.txt") }; esperar(0.4)
        // Mover, deshacer, conflicto con cada respuesta.
        ver("C", "uno.txt"); marcar("uno.txt"); _ = menu("Cortar"); ver("D", "dos.txt"); si("pegar mueve", menu("Pegar") && hasta { lee("D/uno.txt") == "de C/uno.txt" && !hay("C/uno.txt") }); esperar(0.4)
        si("el corte se gasta", c.urls.isEmpty && !menu("Pegar")); si("⌘Z lo devuelve", menu("Deshacer") && hasta { hay("C/uno.txt") && !hay("D/uno.txt") }); esperar(0.4)
        for (b, f) in [("Omitir", { hay("C/dos.txt") && lee("D/dos.txt") == "de D/dos.txt" }), ("Cancelar", { hay("C/dos.txt") && lee("D/dos.txt") == "de D/dos.txt" }), ("Conservar ambos", { !hay("C/dos.txt") && lee("D/dos 2.txt") == "de C/dos.txt" && lee("D/dos.txt") == "de D/dos.txt" }), ("Reemplazar", { !hay("C/dos.txt") && lee("D/dos.txt") == "de C/dos.txt" })] as [(String, () -> Bool)] {
            ver("C", "dos.txt"); marcar("dos.txt"); _ = menu("Cortar"); ver("D", "dos.txt"); _ = menu("Pegar")
            si("conflicto: \(b)", hoja(b) && hasta { f() } && c.urls.isEmpty, "\(nombres())"); esperar(0.5)
            if !hay("C/dos.txt") { _ = menu("Deshacer"); si("y ⌘Z", hasta { lee("C/dos.txt") == "de C/dos.txt" && lee("D/dos.txt") == "de D/dos.txt" && !hay("D/dos 2.txt") }); esperar(0.4) }
        }
        // Varias carpetas de origen, enlace simbólico y uno que ya no está.
        c.cortar([u("C/enlace"), u("E/otro.txt"), u("C/uno.txt")]); try! fm.removeItem(at: u("C/uno.txt")); ver("D", "dos.txt"); _ = menu("Pegar")
        si("varias carpetas y un enlace: se mueven, y avisa del que ya no está", hoja("Aceptar") && hasta { hay("D/otro.txt") && !hay("E/otro.txt") && !hay("C/enlace") } && (try? fm.destinationOfSymbolicLink(atPath: u("D/enlace").path)) != nil)
        // Una carpeta dentro de sí misma, y pegar con el clic derecho en una carpeta.
        ver("C", "caja"); marcar("caja"); _ = menu("Cortar"); ver("C/caja", "dentro.txt"); _ = menu("Pegar"); si("una carpeta dentro de sí misma: avisa y sigue igual", hoja("Aceptar") && lee("C/caja/dentro.txt") == "de C/caja/dentro.txt")
        ver("C", "tres.txt"); marcar("tres.txt"); _ = menu("Cortar"); marcar("caja"); let md = v.menuContextual(p).items.first { $0.title == "Pegar en «caja»" }
        si("clic derecho en una carpeta: pega dentro", md != nil && v.validateMenuItem(md!) && { v.pegarDentro(md!); return hasta { hay("C/caja/tres.txt") && !hay("C/tres.txt") } }()); esperar(0.4)
        si("Cortar y Pegar en el clic derecho", v.menuContextual(p).items.contains { $0.title == "Cortar" } && { p.vista.seleccionar([], revelar: false); return v.menuContextual(p).items.contains { $0.title == "Pegar" } }())
        // Sin permiso de escritura en el destino o en el origen.
        try! fm.createDirectory(at: u("F"), withIntermediateDirectories: true); try! fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: u("F").path)
        ver("C", "dos.txt"); marcar("dos.txt"); _ = menu("Cortar"); ver("F"); _ = menu("Pegar"); si("destino sin permiso: avisa y no se pierde", hoja("Aceptar") && lee("C/dos.txt") == "de C/dos.txt")
        try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u("F").path); try! fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: u("C").path)
        ver("C", "dos.txt"); marcar("dos.txt"); si("origen sin permiso: Cortar desactivado", !menu("Cortar") && c.urls.isEmpty); try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u("C").path)
        si("lo protegido no se corta", !["/", "/System/Library", "/Applications", "/Users", Entorno.raiz!.appendingPathComponent(".papelera/x").path, fm.homeDirectoryForCurrentUser.path, fm.homeDirectoryForCurrentUser.appendingPathComponent("Documents").path].contains { Corte.sePuede(URL(fileURLWithPath: $0)) })
        // Escribiendo un nombre, ⌘X es del texto.
        esperar(0.3); marcar("dos.txt"); tecla(36, "\r"); hasta { w.firstResponder is NSTextView }; si("escribiendo un nombre, Cortar es del texto", w.firstResponder is NSTextView && !menu("Cortar") && !menu("Pegar") && c.urls.isEmpty); (w.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:))); esperar(0.3)
        si("⌥⌘V mueve lo copiado", { marcar("dos.txt"); _ = menu("Copiar"); ver("E"); return menu("Mover aquí lo copiado") && hasta { hay("E/dos.txt") && !hay("C/dos.txt") } }()); esperar(0.4)
        secciones(v, hoja: { hoja($0) }, menu: { menu($0) })
        w.orderOut(nil)
        print("\(bien) correctas, \(mal) fallos")
        return mal == 0 ? 0 : 1
    }
}
