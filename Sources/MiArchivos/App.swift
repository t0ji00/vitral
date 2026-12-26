import AppKit
import Nucleo

final class App: NSObject, NSApplicationDelegate {
    private(set) var ventanas: [Ventana] = []
    var alArrancar: ((Ventana) -> Void)?

    func applicationDidFinishLaunching(_ n: Notification) {
        Ajustes.yo.aplicar()
        NSApp.mainMenu = Self.menu()
        NSApp.servicesProvider = self
        // `--abrir CARPETA`: carpeta de la primera ventana. Si no, se recupera lo que había al salir.
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--abrir"), a.count > i + 1 { nuevaVentana(URL(fileURLWithPath: a[i + 1])) } else { restaurar() }
        arrancada = true
        let v = ventanas[0]
        pendientes.forEach { $0() }; pendientes = []
        NSApp.activate()
        alArrancar?(v)
    }
    // MARK: Recordar ventanas
    private var arrancada = false
    private var pendientes: [() -> Void] = []
    private var guardado: DispatchWorkItem?
    func guardarPronto() {
        guard arrancada, guardado == nil else { return }
        let w = DispatchWorkItem { [weak self] in
            self?.guardado = nil
            // Con el botón pulsado se está moviendo o estirando la ventana: se guarda al soltar.
            if NSEvent.pressedMouseButtons & 1 != 0 { self?.guardarPronto() } else { self?.guardar() }
        }
        guardado = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    }
    /// Sin ventanas no se guarda nada: al cerrar la última se conserva cómo estaba.
    private func guardar() { if !ventanas.isEmpty { Ajustes.almacen.set(ventanas.map(\.guardable), forKey: "ventanas") } }
    private func restaurar() {
        let g = Ajustes.almacen.array(forKey: "ventanas") as? [[String: Any]] ?? []
        if g.isEmpty { nuevaVentana(Entorno.inicio) } else { g.prefix(8).forEach { mostrar(Ventana(guardada: $0)) } }
    }

    // MARK: Abrir desde fuera: «Abrir con», icono, servicio y miarchivos://
    func application(_ a: NSApplication, open urls: [URL]) {
        let f = urls.filter(\.isFileURL)
        cuandoArranque { urls.filter { !$0.isFileURL }.forEach(self.atender); if !f.isEmpty { self.recibir(f) } }
    }
    /// Lo que mandan las demás apps al abrir una carpeta o con «Mostrar en Finder»: ambas cosas llegan igual, como archivos que abrir.
    /// Las carpetas y discos se abren; los archivos y paquetes nunca se ejecutan, solo se enseñan seleccionados, juntos si comparten carpeta.
    func recibir(_ urls: [URL]) {
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Self.repartir(urls)
            DispatchQueue.main.async { self.ensenar(r) }
        }
    }
    struct Reparto { var abrir: [URL] = [], marcar: [(carpeta: URL, archivos: [URL])] = [], faltan: [String] = [], carpetasFinder: [URL] = [], archivosFinder: [URL] = [], papelera = false }
    private static func repartir(_ urls: [URL]) -> Reparto {
        var r = Reparto()
        let papeleras = Entorno.zonasPapelera().map(\.path)
        for x in urls.prefix(500) {
            let u = x.standardizedFileURL
            guard Disco.existe(u), Entorno.permitida(u) else { r.faltan.append(u.path); continue }
            if u.path == "/" || Elemento(url: u).esCarpeta {
                if papeleras.contains(u.path) { r.papelera = true } else if !legible(u) { r.carpetasFinder.append(u) } else if !r.abrir.contains(u) { r.abrir.append(u) }
                continue
            }
            let c = u.deletingLastPathComponent()
            if !legible(c) { r.archivosFinder.append(u); continue }
            if let i = r.marcar.firstIndex(where: { $0.carpeta.path == c.path }) { r.marcar[i].archivos.append(u) } else { r.marcar.append((carpeta: c, archivos: [u])) }
        }
        return r
    }
    private func ensenar(_ r: Reparto) {
        // Lo que macOS no deja leer a Vitral lo enseña Finder, pedido por su nombre: con la app predeterminada volvería aquí.
        if !r.carpetasFinder.isEmpty { NSWorkspace.shared.open(r.carpetasFinder, withApplicationAt: Predeterminada.urlFinder, configuration: NSWorkspace.OpenConfiguration()) }
        if !r.archivosFinder.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(r.archivosFinder) }
        enviadoAFinder += r.carpetasFinder.count + r.archivosFinder.count
        guard r.papelera || !r.abrir.isEmpty || !r.marcar.isEmpty || !r.faltan.isEmpty else { return }
        let v = principal
        v.window?.deminiaturize(nil); v.window?.makeKeyAndOrderFront(nil); NSApp.activate()
        if !r.abrir.isEmpty || !r.marcar.isEmpty {
            v.cerrarModal(); v.cerrarSeccion()
            for u in r.abrir.prefix(20) { v.activo.mostrarEnPestana(u) }
            for m in r.marcar.prefix(20) { v.activo.mostrarEnPestana(m.carpeta, marcar: m.archivos) }
            v.activo.enfocar()
        } else if r.papelera { v.abrirSeccion(.papelera) }
        if !r.faltan.isEmpty { v.avisar("No se encuentra ese elemento", "Puede que se haya movido, renombrado o eliminado:\n" + r.faltan.prefix(5).joined(separator: "\n")) }
    }
    private(set) var enviadoAFinder = 0
    private static func legible(_ u: URL) -> Bool {
        guard let d = opendir(u.path) else { return errno != EPERM && errno != EACCES }
        closedir(d); return true
    }
    private func cuandoArranque(_ f: @escaping () -> Void) { arrancada ? f() : pendientes.append(f) }
    var principal: Ventana { ventanas.first { $0.window?.isKeyWindow == true } ?? ventanas.first { $0.window?.isMainWindow == true } ?? ventanas.last ?? nuevaVentana(Entorno.inicio) }

    enum Peticion: Equatable { case abrir(String), mostrar(String), mala }
    /// Interpreta `miarchivos://abrir?ruta=…` y `miarchivos://mostrar?ruta=…`. Cualquier otra cosa se rechaza.
    static func interpretar(_ u: URL) -> Peticion {
        guard u.scheme?.lowercased() == "miarchivos", let c = URLComponents(url: u, resolvingAgainstBaseURL: false), c.path.isEmpty || c.path == "/",
              c.user == nil, c.port == nil, let q = c.queryItems, q.count == 1, q[0].name == "ruta", let r = q[0].value,
              r.hasPrefix("/"), !r.contains("\0"), r.utf8.count < 1024 else { return .mala }
        let n = (r as NSString).standardizingPath
        // /net monta discos de red con solo mirarlo.
        let m = n.lowercased() + "/"
        guard n.hasPrefix("/"), !["/net/", "/network/servers/", "/system/volumes/data/net/"].contains(where: m.hasPrefix) else { return .mala }
        switch c.host?.lowercased() { case "abrir": return .abrir(n); case "mostrar": return .mostrar(n); default: return .mala }
    }
    /// Solo enseña: una carpeta se abre en una pestaña y cualquier otra cosa se selecciona en la suya.
    func atender(_ u: URL) {
        let v = principal
        v.window?.deminiaturize(nil); v.window?.makeKeyAndOrderFront(nil); NSApp.activate()
        let ruta: String, dentro: Bool
        if u.isFileURL { ruta = u.path; dentro = true } else {
            switch Self.interpretar(u) {
            case .abrir(let r): ruta = r; dentro = true
            case .mostrar(let r): ruta = r; dentro = false
            case .mala: v.avisar("No se pudo abrir el enlace", "El enlace no es válido."); return
            }
        }
        let e = Elemento(url: URL(fileURLWithPath: ruta))
        guard Disco.existe(e.url), Entorno.permitida(e.url) else { v.avisar("No se encuentra ese elemento", "Puede que se haya movido, renombrado o eliminado:\n\(ruta)"); return }
        v.cerrarModal(); v.cerrarSeccion()
        if dentro && e.esCarpeta || ruta == "/" { v.activo.mostrarEnPestana(e.url) } else { v.activo.mostrarEnPestana(e.url.deletingLastPathComponent(), marcar: [e.url]) }
        v.activo.enfocar()
    }
    @objc func abrirServicio(_ p: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let u = p.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !u.isEmpty else { error.pointee = "No hay ninguna carpeta que abrir."; return }
        cuandoArranque { u.prefix(20).forEach(self.atender) }
    }
    private var menuIcono: NSMenu?
    func applicationDockMenu(_ s: NSApplication) -> NSMenu? {
        let m = NSMenu()
        for u in Ajustes.yo.recientes { m.addItem(MenuCierre(nombreCarpeta(u)) { [weak self] in self?.atender(u) }) }
        if m.numberOfItems > 0 { m.insertItem(.sectionHeader(title: "Carpetas recientes"), at: 0); m.addItem(.separator()) }
        m.addItem(MenuCierre("Ventana nueva") { [weak self] in NSApp.activate(); self?.nuevaVentana(Entorno.inicio) })
        menuIcono = m
        return m
    }

    @discardableResult func nuevaVentana(_ u: URL) -> Ventana { mostrar(Ventana(u)) }
    func recuperar(_ g: [String: Any]) -> Ventana { mostrar(Ventana(guardada: g)) }
    @discardableResult private func mostrar(_ v: Ventana) -> Ventana {
        ventanas.append(v)
        v.showWindow(nil)
        v.window?.makeKeyAndOrderFront(nil)
        v.activo.enfocar()
        return v
    }
    @objc func nuevaVentanaMenu(_ s: Any?) { nuevaVentana(ventanas.last { $0.window?.isKeyWindow == true }?.activo.pestana.url ?? Entorno.inicio) }
    func cerrada(_ v: Ventana) { guardar(); ventanas.removeAll { $0 === v } }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows f: Bool) -> Bool { if !f, ventanas.isEmpty { restaurar() }; return true }
    func applicationWillTerminate(_ n: Notification) { ParaVer.limpiar() }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        guardar()
        guard !Operaciones.yo.cursos.isEmpty else { return .terminateNow }
        let a = NSAlert()
        a.messageText = "Hay operaciones en curso"
        a.informativeText = "Si sales ahora se cancelan. Los originales no se tocan."
        a.addButton(withTitle: "Seguir"); a.addButton(withTitle: "Cancelar operaciones y salir")
        guard a.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        Operaciones.yo.cursos.forEach { $0.trabajo.cancelar() }
        // Se espera a que limpien sus temporales antes de cerrar.
        func esperar(_ n: Int) {
            if Operaciones.yo.cursos.isEmpty || n == 0 { NSApp.reply(toApplicationShouldTerminate: true) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { esperar(n - 1) } }
        }
        esperar(100)
        return .terminateLater
    }

    static func menu() -> NSMenu {
        let barra = NSMenu()
        func grupo(_ t: String, _ f: (NSMenu) -> Void) { let i = NSMenuItem(), m = NSMenu(title: t); f(m); i.submenu = m; barra.addItem(i) }
        func item(_ m: NSMenu, _ t: String, _ a: Selector?, _ k: String = "", _ mod: NSEvent.ModifierFlags = .command, obj: Any? = nil, tag: Int = 0) {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = mod; i.representedObject = obj; i.tag = tag; m.addItem(i)
        }
        func tecla(_ c: Int) -> String { String(UnicodeScalar(c)!) }
        let arriba = tecla(NSUpArrowFunctionKey), abajo = tecla(NSDownArrowFunctionKey)
        grupo("\(Entorno.nombre)") { m in
            item(m, "Acerca de \(Entorno.nombre)", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
            m.addItem(.separator()); item(m, "Ajustes…", #selector(Ventana.mostrarAjustes), ",")
            m.addItem(.separator())
            item(m, "Ocultar \(Entorno.nombre)", #selector(NSApplication.hide(_:)), "h"); item(m, "Ocultar otros", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]); item(m, "Mostrar todo", #selector(NSApplication.unhideAllApplications(_:)))
            m.addItem(.separator()); item(m, "Salir de \(Entorno.nombre)", #selector(NSApplication.terminate(_:)), "q")
        }
        grupo("Archivo") { m in
            item(m, "Ventana nueva", #selector(App.nuevaVentanaMenu), "n"); item(m, "Pestaña nueva", #selector(Ventana.nuevaPestana), "t"); item(m, "Carpeta nueva", #selector(Ventana.nuevaCarpeta), "n", [.command, .shift])
            m.addItem(.separator())
            item(m, "Abrir", #selector(Ventana.abrir), "o"); item(m, "Vista Rápida", #selector(Ventana.vistaRapida), "y"); item(m, "Información", #selector(Ventana.alternarInfo), "i")
            m.addItem(.separator())
            item(m, "Renombrar", #selector(Ventana.renombrarSel)); item(m, "Duplicar", #selector(Ventana.duplicar), "d"); item(m, "Comprimir", #selector(Ventana.comprimir)); item(m, "Descomprimir", #selector(Ventana.descomprimir))
            item(m, "Mostrar en Finder", #selector(Ventana.mostrarEnFinder)); item(m, "Añadir a favoritos", #selector(Ventana.anadirFavorito), "t", [.command, .control])
            m.addItem(.separator())
            item(m, "Mover a la Papelera", #selector(Ventana.aPapelera), "\u{8}"); item(m, "Buscar", #selector(Ventana.enfocarBusqueda), "f")
            m.addItem(.separator())
            item(m, "Cerrar pestaña", #selector(Ventana.cerrarPestana), "w"); item(m, "Cerrar ventana", #selector(NSWindow.performClose(_:)), "w", [.command, .shift])
        }
        grupo("Edición") { m in
            item(m, "Deshacer", #selector(Ventana.deshacer), "z"); item(m, "Rehacer", #selector(Ventana.rehacer), "z", [.command, .shift])
            m.addItem(.separator())
            item(m, "Cortar", #selector(NSText.cut(_:)), "x"); item(m, "Copiar", #selector(NSText.copy(_:)), "c"); item(m, "Pegar", #selector(NSText.paste(_:)), "v")
            item(m, "Mover aquí lo copiado", #selector(Ventana.pegarMoviendo), "v", [.command, .option]); item(m, "Copiar ruta", #selector(Ventana.copiarRuta), "c", [.command, .option])
            item(m, "Seleccionar todo", #selector(NSText.selectAll(_:)), "a")
        }
        grupo("Visualización") { m in
            item(m, "Como iconos", #selector(Ventana.verIconos), "1"); item(m, "Como lista", #selector(Ventana.verLista), "2"); item(m, "Como columnas", #selector(Ventana.verColumnas), "3")
            m.addItem(.separator())
            let o = NSMenuItem(title: "Ordenar por", action: nil, keyEquivalent: ""); o.submenu = NSMenu()
            for x in Orden.allCases { item(o.submenu!, x.titulo, #selector(Ventana.ordenarPor), obj: x.rawValue) }
            m.addItem(o)
            item(m, "Iconos más grandes", #selector(Ventana.iconosMayores), "+"); item(m, "Iconos más pequeños", #selector(Ventana.iconosMenores), "-")
            m.addItem(.separator())
            item(m, "Panel de vista previa", #selector(Ventana.alternarInfo), "p", [.command, .shift])
            item(m, "Dos paneles", #selector(Ventana.alternarDoble), "p", [.command, .option]); item(m, "Pasar al otro panel", #selector(Ventana.otroPanel), "\t", .option)
            item(m, "Copiar al otro panel", #selector(Ventana.alOtroPanel)); item(m, "Mover al otro panel", #selector(Ventana.alOtroPanel), tag: 1)
            m.addItem(.separator())
            item(m, "Archivos ocultos", #selector(Ventana.alternarOcultos), ".", [.command, .shift]); item(m, "Pantalla completa", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
        }
        grupo("Ir") { m in
            item(m, "Atrás", #selector(Ventana.irAtras), "["); item(m, "Adelante", #selector(Ventana.irAdelante), "]"); item(m, "Carpeta contenedora", #selector(Ventana.subir), arriba)
            let i = NSMenuItem(title: "Abrir lo seleccionado", action: #selector(Ventana.abrir), keyEquivalent: abajo); m.addItem(i)
            m.addItem(.separator())
            let fm = FileManager.default
            func d(_ x: FileManager.SearchPathDirectory, _ p: String) -> URL { Entorno.raiz?.appendingPathComponent(p) ?? fm.urls(for: x, in: .userDomainMask)[0] }
            item(m, "Inicio", #selector(Ventana.irA), "h", [.command, .shift], obj: Entorno.inicio)
            item(m, "Escritorio", #selector(Ventana.irA), "d", [.command, .shift], obj: d(.desktopDirectory, "Escritorio"))
            item(m, "Documentos", #selector(Ventana.irA), "o", [.command, .shift], obj: d(.documentDirectory, "Documentos"))
            item(m, "Descargas", #selector(Ventana.irA), "l", [.command, .option], obj: d(.downloadsDirectory, "Descargas"))
            item(m, "Aplicaciones", #selector(Ventana.irA), "a", [.command, .shift], obj: URL(fileURLWithPath: "/Applications"))
            item(m, "Desinstalar apps", #selector(Ventana.verAplicaciones)); item(m, "Papelera", #selector(Ventana.verPapelera))
            m.addItem(.separator()); item(m, "Ir a la carpeta…", #selector(Ventana.irACarpeta), "g", [.command, .shift])
        }
        grupo("Ventana") { m in
            item(m, "Minimizar", #selector(NSWindow.performMiniaturize(_:)), "m")
            item(m, "Pestaña siguiente", #selector(Ventana.pestanaSiguiente), "\t", .control); item(m, "Pestaña anterior", #selector(Ventana.pestanaAnterior), "\t", [.control, .shift])
            NSApp.windowsMenu = m
        }
        return barra
    }
}
