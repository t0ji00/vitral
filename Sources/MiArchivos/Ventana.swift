import AppKit
import Nucleo
import Quartz
import SwiftUI

final class VentanaBase: NSWindow {
    var arrastres = 0
    /// Con varias pantallas la ventana la lleva Vitral. En las ventanas con contenido bajo la barra de título, macOS recoloca el marco
    /// en pleno arrastre al cambiar de pantalla, y la ventana salta lejos del ratón. Con una sola pantalla sigue el arrastre de macOS.
    /// `nil` decide según las pantallas; las pruebas lo fijan.
    var arrastrePropio: Bool?
    /// Solo para las pruebas: quién cambia el marco y dónde está el ratón.
    var alMarcar: ((String) -> Void)?, raton: () -> NSPoint = { NSEvent.mouseLocation }
    override func setFrame(_ f: NSRect, display d: Bool) { alMarcar?("setFrame \(Int(f.minX)),\(Int(f.minY))"); super.setFrame(f, display: d) }
    override func performDrag(with e: NSEvent) {
        arrastres += 1; alMarcar?("performDrag")
        guard arrastrePropio ?? (NSScreen.screens.count > 1), !styleMask.contains(.fullScreen) else { super.performDrag(with: e); return }
        // Se agarra por donde se pulsó, no por donde esté ya el ratón.
        let m = convertPoint(toScreen: e.locationInWindow), agarre = NSPoint(x: m.x - frame.minX, y: m.y - frame.minY)
        var movida = false
        while true {
            guard let x = nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: Date(timeIntervalSinceNow: 0.5), inMode: .eventTracking, dequeue: true) else {
                // Si macOS no llegó a avisar de que se soltó, se acaba igualmente.
                if NSEvent.pressedMouseButtons & 1 == 0 { break } else { continue }
            }
            let q = raton()
            // Un clic con un temblor mínimo no mueve la ventana.
            if movida || hypot(q.x - m.x, q.y - m.y) >= 3 { movida = true; setFrameOrigin(Self.origen(raton: q, agarre: agarre, alto: frame.height)) }
            if x.type == .leftMouseUp { break }
        }
    }
    /// Sigue al ratón, sin meter la barra de título bajo la barra de menús de la pantalla donde está.
    static func origen(raton q: NSPoint, agarre g: NSPoint, alto: CGFloat) -> NSPoint {
        let techo = NSScreen.screens.first { NSMouseInRect(q, $0.frame, false) }?.visibleFrame.maxY ?? .greatestFiniteMagnitude
        return NSPoint(x: q.x - g.x, y: min(q.y - g.y, techo - alto))
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func keyDown(with e: NSEvent) { if (windowController as? Ventana)?.teclaSuelta(e) != true { super.keyDown(with: e) } }
}

final class Ventana: NSWindowController, NSWindowDelegate, NSMenuItemValidation, NSSearchFieldDelegate, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private(set) var paneles: [Panel] = []
    private(set) var activo: Panel!
    private(set) var lateral: Lateral!
    private let filaPaneles = NSStackView()
    let titulo = etiqueta("", Tema.redonda(17, .bold))
    private(set) var bAtras: BotonIcono!
    private var bAdelante: BotonIcono!, bDoble: BotonIcono!, bInfo: BotonIcono!
    private var bModos: [ModoVista: BotonIcono] = [:]
    private var bNueva: BotonIcono!
    private let cuerpo = NSStackView()
    /// Papelera o Aplicaciones, en lugar de los paneles.
    private(set) var seccion: SeccionTabla?
    let busqueda = NSSearchField()
    let previa = VistaPrevia()
    let tarjetaInfo = Tarjeta()
    private var anchoInfo: NSLayoutConstraint!
    private(set) var modal: CapaModal?
    private var previsual: [Elemento] = []

    convenience init(_ u: URL) { self.init(guardada: ["paneles": [["pestanas": [Pestana(u).guardable]]]]) }
    /// Reconstruye una ventana a partir de lo guardado con `guardable`.
    init(guardada g: [String: Any]) {
        let w = VentanaBase(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 740), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        super.init(window: w)
        w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 760, height: 460)
        w.tabbingMode = .disallowed
        w.delegate = self
        w.isOpaque = false; w.backgroundColor = .clear
        let listas = (g["paneles"] as? [[String: Any]] ?? []).prefix(2).compactMap { d -> ([Pestana], Int)? in
            let l = (d["pestanas"] as? [[String: Any]] ?? []).compactMap(Pestana.init(_:))
            return l.isEmpty ? nil : (l, d["indice"] as? Int ?? 0)
        }
        montar(listas.isEmpty ? [([Pestana(Entorno.inicio)], 0)] : Array(listas), activo: g["activo"] as? Int ?? 0)
        if !Entorno.captura { w.center() }
        if let f = (g["marco"] as? String).map(NSRectFromString), f.width >= w.minSize.width, f.height >= w.minSize.height,
           NSScreen.screens.contains(where: { $0.visibleFrame.intersection(f).width > 200 && $0.visibleFrame.intersection(f).height > 150 }) { w.setFrame(f, display: false) }
        NotificationCenter.default.addObserver(self, selector: #selector(ajuste), name: .ajustesCambiados, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    var guardable: [String: Any] {
        ["paneles": paneles.map(\.guardable), "activo": paneles.firstIndex { $0 === activo } ?? 0, "marco": NSStringFromRect(window?.frame ?? .zero)]
    }
    func windowDidMove(_ n: Notification) { (NSApp.delegate as? App)?.guardarPronto() }

    private func montar(_ listas: [([Pestana], Int)], activo cual: Int) {
        let raiz = window!.contentView!
        Fondo(frame: raiz.bounds).llenar(raiz)
        paneles = listas.map { Panel($0.0, $0.1, ventana: self) }
        activo = paneles[paneles.indices.contains(cual) ? cual : 0]
        paneles.forEach { $0.activo = $0 === activo }

        let tLateral = Tarjeta()
        tLateral.translatesAutoresizingMaskIntoConstraints = false
        raiz.addSubview(tLateral)
        lateral = Lateral(self)
        lateral.llenar(tLateral, NSEdgeInsets(top: 40, left: 0, bottom: 8, right: 0))

        bAtras = BotonIcono("chevron.left", "Atrás", self, #selector(irAtras))
        bAdelante = BotonIcono("chevron.right", "Adelante", self, #selector(irAdelante))
        for m in ModoVista.allCases { bModos[m] = BotonIcono(m.simbolo, m.titulo, tam: 12, self, m == .iconos ? #selector(verIconos) : m == .lista ? #selector(verLista) : #selector(verColumnas)) }
        bDoble = BotonIcono("rectangle.split.2x1", "Dos paneles", self, #selector(alternarDoble))
        bInfo = BotonIcono("sidebar.right", "Vista previa (⇧⌘P)", self, #selector(alternarInfo))
        bNueva = BotonIcono("folder.badge.plus", "Carpeta nueva", self, #selector(nuevaCarpeta))
        busqueda.placeholderString = "Buscar"
        busqueda.delegate = self
        busqueda.sendsSearchStringImmediately = true
        busqueda.target = self; busqueda.action = #selector(buscar)
        busqueda.controlSize = .large
        busqueda.translatesAutoresizingMaskIntoConstraints = false
        busqueda.widthAnchor.constraint(equalToConstant: 190).isActive = true
        let muelle = NSView(); muelle.setContentHuggingPriority(.init(1), for: .horizontal)
        let barra = NSStackView(views: [Capsula([bAtras, bAdelante]), titulo, muelle, Capsula(ModoVista.allCases.map { bModos[$0]! }), Capsula([bNueva, bDoble, bInfo]), busqueda])
        barra.spacing = 10; barra.alignment = .centerY
        barra.translatesAutoresizingMaskIntoConstraints = false
        raiz.addSubview(barra)

        filaPaneles.orientation = .horizontal; filaPaneles.spacing = 10; filaPaneles.distribution = .fillEqually
        paneles.forEach { filaPaneles.addArrangedSubview($0) }
        let asa = AsaAncho(); asa.translatesAutoresizingMaskIntoConstraints = false
        asa.alMover = { [weak self] d in guard let self else { return }; Ajustes.yo.anchoInfo = Double(min(max(self.anchoInfo.constant + d, Self.anchoMin), min(620, self.cabePrevia))); self.colocarPrevia() }
        tarjetaInfo.addSubview(asa)
        NSLayoutConstraint.activate([asa.leadingAnchor.constraint(equalTo: tarjetaInfo.leadingAnchor), asa.widthAnchor.constraint(equalToConstant: 8), asa.topAnchor.constraint(equalTo: tarjetaInfo.topAnchor), asa.bottomAnchor.constraint(equalTo: tarjetaInfo.bottomAnchor)])
        tarjetaInfo.isHidden = true
        anchoInfo = tarjetaInfo.widthAnchor.constraint(equalToConstant: 280); anchoInfo.priority = .init(990); anchoInfo.isActive = true
        cuerpo.addArrangedSubview(filaPaneles); cuerpo.addArrangedSubview(tarjetaInfo)
        cuerpo.orientation = .horizontal; cuerpo.spacing = 10; cuerpo.distribution = .fill
        cuerpo.translatesAutoresizingMaskIntoConstraints = false
        raiz.addSubview(cuerpo)
        let bandeja = NSHostingView(rootView: BandejaOperaciones())
        bandeja.translatesAutoresizingMaskIntoConstraints = false
        raiz.addSubview(bandeja)
        let e: CGFloat = 10
        NSLayoutConstraint.activate([
            tLateral.leadingAnchor.constraint(equalTo: raiz.leadingAnchor, constant: e), tLateral.topAnchor.constraint(equalTo: raiz.topAnchor, constant: e),
            tLateral.bottomAnchor.constraint(equalTo: raiz.bottomAnchor, constant: -e), tLateral.widthAnchor.constraint(equalToConstant: 208),
            barra.leadingAnchor.constraint(equalTo: tLateral.trailingAnchor, constant: 12), barra.trailingAnchor.constraint(equalTo: raiz.trailingAnchor, constant: -14),
            barra.topAnchor.constraint(equalTo: raiz.topAnchor, constant: 10), barra.heightAnchor.constraint(equalToConstant: 34),
            cuerpo.leadingAnchor.constraint(equalTo: tLateral.trailingAnchor, constant: e), cuerpo.trailingAnchor.constraint(equalTo: raiz.trailingAnchor, constant: -e),
            cuerpo.topAnchor.constraint(equalTo: barra.bottomAnchor, constant: e), cuerpo.bottomAnchor.constraint(equalTo: raiz.bottomAnchor, constant: -e),
            tarjetaInfo.heightAnchor.constraint(equalTo: cuerpo.heightAnchor), filaPaneles.heightAnchor.constraint(equalTo: cuerpo.heightAnchor),
            bandeja.trailingAnchor.constraint(equalTo: raiz.trailingAnchor, constant: -26), bandeja.bottomAnchor.constraint(equalTo: raiz.bottomAnchor, constant: -44),
        ])
        paneles.forEach { $0.heightAnchor.constraint(equalTo: filaPaneles.heightAnchor).isActive = true }
        refrescarBarra()
    }

    /// Mismo margen que los títulos de la barra lateral.
    static let margenBotones: CGFloat = 28
    /// Distancia entre botones que usa macOS, medida en una ventana normal.
    static let separacionEstandar: CGFloat = {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true)
        guard let a = w.standardWindowButton(.closeButton), let b = w.standardWindowButton(.miniaturizeButton), b.frame.minX > a.frame.minX else { return 20 }
        return b.frame.minX - a.frame.minX
    }()
    /// Distancia del borde superior al centro de la fila de botones, título y búsqueda.
    static let centroBarra: CGFloat = 27
    private var colocando = false
    /// Cuántas veces hubo que devolver un botón a su sitio (para las pruebas).
    private(set) var recolocados = 0
    private var vigilados: [NSView] = []
    private var repaso = false
    /// Otra pasada antes de dibujar, por si macOS seguía colocando la barra cuando se movieron.
    private func repasar() {
        guard !repaso else { return }
        repaso = true
        RunLoop.main.perform(inModes: [.common]) { [weak self] in self?.repaso = false; self?.colocarBotones() }
    }
    /// Los botones de la ventana van dentro de la tarjeta lateral, a la altura del título. macOS los devuelve a su esquina
    /// cada vez que rehace la barra de título (basta con cambiar el título), así que se recolocan en cuanto se mueven.
    @objc func colocarBotones() {
        guard !colocando, let w = window, !w.styleMask.contains(.fullScreen) else { return }
        let b = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { w.standardWindowButton($0) }
        guard b.count == 3, let barra = b[0].superview, let caja = barra.superview, let marco = caja.superview else { return }
        colocando = true
        defer { colocando = false }
        // La zona que los contiene mide lo justo para que queden centrados y enteros: fuera de ella no se dibujan ni se pulsan.
        let alto = Self.centroBarra * 2, zona = NSRect(x: 0, y: marco.isFlipped ? 0 : marco.bounds.height - alto, width: marco.bounds.width, height: alto)
        // Mover uno puede hacer que macOS recoloque otro en el acto: se repite hasta que nada cambie.
        for _ in 0..<4 {
            var cambio = false
            if caja.frame != zona { caja.frame = zona; cambio = true }
            if barra.frame != caja.bounds { barra.frame = caja.bounds; cambio = true }
            for (i, x) in b.enumerated() {
                let o = NSPoint(x: Self.margenBotones + CGFloat(i) * Self.separacionEstandar, y: (alto - x.frame.height) / 2)
                if x.frame.origin != o { x.setFrameOrigin(o); cambio = true; recolocados += 1 }
            }
            if !cambio { break }
            repasar()
        }
        let todos = b + [barra, caja]
        guard vigilados != todos else { return }
        for v in vigilados { NotificationCenter.default.removeObserver(self, name: NSView.frameDidChangeNotification, object: v) }
        for v in todos { v.postsFrameChangedNotifications = true; NotificationCenter.default.addObserver(self, selector: #selector(colocarBotones), name: NSView.frameDidChangeNotification, object: v) }
        vigilados = todos
    }
    func windowDidResize(_ n: Notification) { colocarBotones(); let v = previaVisible; colocarPrevia(); if v != previaVisible { seleccionCambio(activo) }; (NSApp.delegate as? App)?.guardarPronto() }
    func windowDidExitFullScreen(_ n: Notification) { colocarBotones() }

    @objc private func ajuste(_ n: Notification) {
        switch n.object as? String {
        case "ocultos", "carpetasPrimero", "icono", "carpetasAcento": paneles.forEach { $0.recargar() }
        case "info": refrescarBarra(); seleccionCambio(activo)
        case "acento": if Ajustes.yo.carpetasAcento { paneles.forEach { $0.recargar() } }; pintarTodo(window?.contentView); paneles.forEach { $0.vista.repintarSeleccion() }
        default: break
        }
    }
    private func pintarTodo(_ v: NSView?) { v?.needsDisplay = true; v?.subviews.forEach { pintarTodo($0) } }

    // MARK: Estado
    func activar(_ p: Panel) {
        guard p !== activo else { return }
        activo = p
        paneles.forEach { $0.activo = $0 === p }
        refrescarBarra(); seleccionCambio(p)
    }
    func refrescarBarra() {
        guard lateral != nil, let p = activo else { return }
        let t = seccion?.tipo.titulo ?? p.pestana.titulo, texto = seccion?.texto ?? p.pestana.texto, normal = seccion == nil
        titulo.stringValue = t
        if window?.title != t { window?.title = t; colocarBotones() }
        bAtras.isEnabled = !normal || !p.pestana.atras.isEmpty; bAdelante.isEnabled = normal && !p.pestana.adelante.isEmpty
        for (m, b) in bModos { b.activo = normal && m == p.pestana.modo; b.isEnabled = normal }
        bDoble.activo = normal && paneles.count > 1; bInfo.activo = normal && Ajustes.yo.info
        [bNueva, bDoble, bInfo].forEach { $0?.isEnabled = normal }
        if busqueda.stringValue != texto { busqueda.stringValue = texto }
        colocarPrevia()
        lateral.marcar()
        (NSApp.delegate as? App)?.guardarPronto()
    }
    func seleccionCambio(_ p: Panel) {
        guard p === activo, seccion == nil else { return }
        colocarPrevia()
        if previaVisible { previa.poner(p.seleccion); (p.vista as? VistaColumnas)?.ajustarPrevia() } else { previa.vaciar() }
        if !Entorno.captura, QLPreviewPanel.sharedPreviewPanelExists(), let q = QLPreviewPanel.shared(), q.isVisible, q.dataSource === self {
            previsual = p.seleccion
            q.reloadData()
        }
    }
    func windowDidBecomeKey(_ n: Notification) { colocarBotones(); paneles.forEach { $0.vista.repintarSeleccion() } }
    func windowDidResignKey(_ n: Notification) { colocarBotones(); paneles.forEach { $0.vista.repintarSeleccion() } }
    func windowWillClose(_ n: Notification) { (NSApp.delegate as? App)?.cerrada(self) }

    // MARK: Vista previa
    static let anchoMin: CGFloat = 200
    /// Lo que queda para el panel sin estrechar demasiado las listas.
    private var cabePrevia: CGFloat { (window?.contentView?.bounds.width ?? 0) - 208 - 30 - CGFloat(paneles.count) * 260 - CGFloat(paneles.count) * 10 }
    /// Con un solo panel en columnas es la última columna; si no, el panel derecho. Nunca los dos.
    private var previaEnColumnas: VistaColumnas? { paneles.count == 1 ? activo.vista as? VistaColumnas : nil }
    private(set) var previaVisible = false
    private func colocarPrevia() {
        guard anchoInfo != nil else { return }
        let quiere = Ajustes.yo.info && seccion == nil, col = quiere ? previaEnColumnas : nil, lado = quiere && col == nil && cabePrevia >= Self.anchoMin
        for p in paneles { if let c = p.vista as? VistaColumnas, c !== col { c.alojar(nil) } }
        if let col { col.alojar(previa) } else if lado, previa.superview !== tarjetaInfo {
            previa.removeFromSuperview(); previa.isHidden = false; previa.llenar(tarjetaInfo)
            // El asa queda por encima.
            if let a = tarjetaInfo.subviews.first(where: { $0 is AsaAncho }) { tarjetaInfo.addSubview(a, positioned: .above, relativeTo: nil) }
        }
        let a = min(CGFloat(Ajustes.yo.anchoInfo), max(Self.anchoMin, cabePrevia))
        if anchoInfo.constant != a { anchoInfo.constant = a }
        if tarjetaInfo.isHidden == lado { tarjetaInfo.isHidden = !lado }
        previaVisible = lado || col != nil
    }
    /// Teclas que llegan a la ventana porque el foco no está en ninguna lista: tras pulsar un botón o al cerrar una hoja.
    func teclaSuelta(_ e: NSEvent) -> Bool {
        guard modal == nil, e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return false }
        if e.keyCode == 53, !Corte.yo.vigente.isEmpty { Corte.yo.anular(vaciar: true); return true }
        if e.keyCode == 49 { enfocarContenido(); vistaRapida(nil); return true }
        guard window?.firstResponder === window, [123, 124, 125, 126].contains(e.keyCode) else { return false }
        enfocarContenido(); (seccion?.tabla ?? activo.vista.principal).keyDown(with: e)
        return true
    }

    // MARK: Capas modales
    func presentar<V: View>(_ v: V) {
        cerrarModal()
        guard let r = window?.contentView else { return }
        let c = CapaModal(v) { [weak self] in self?.cerrarModal() }
        c.llenar(r)
        modal = c
        window?.makeFirstResponder(c)
    }
    func cerrarModal() { guard modal != nil else { return }; modal?.removeFromSuperview(); modal = nil; enfocarContenido() }
    private func enfocarContenido() { if let s = seccion { s.enfocar() } else { activo.enfocar() } }

    // MARK: Papelera y Aplicaciones
    @objc func verPapelera(_ s: Any?) { abrirSeccion(.papelera) }
    @objc func verAplicaciones(_ s: Any?) { abrirSeccion(.aplicaciones) }
    func abrirSeccion(_ t: TipoSeccion) {
        if let s = seccion, s.tipo == t { s.recargar(); s.enfocar(); return }
        cerrarSeccion()
        activo.cerrarEditor()
        let s: SeccionTabla = t == .papelera ? SeccionPapelera(self) : SeccionApps(self)
        seccion = s
        filaPaneles.isHidden = true; colocarPrevia(); previa.vaciar()
        cuerpo.insertArrangedSubview(s, at: 0)
        s.heightAnchor.constraint(equalTo: cuerpo.heightAnchor).isActive = true
        refrescarBarra(); s.recargar(); s.enfocar()
    }
    func cerrarSeccion() {
        guard let s = seccion else { return }
        seccion = nil
        s.parar(); s.removeFromSuperview()
        filaPaneles.isHidden = false; colocarPrevia()
        paneles.forEach { $0.recargar() }
        refrescarBarra(); seleccionCambio(activo); activo.enfocar()
    }
    /// Lo que se puede mandar a la Papelera de un arrastre.
    static func paraPapelera(_ i: NSDraggingInfo) -> [URL] {
        (i.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).filter { !Entorno.enPapelera($0) }
    }
    /// Lo que tarda en saberse (restos) se busca fuera del hilo principal; la hoja aparece al terminar.
    func desinstalar(_ u: URL) {
        DispatchQueue.global(qos: .userInitiated).async {
            let d = Entorno.desinstalador, a = d.app(u), t = d.instaladas()
            let r = a.map { $0.bloqueo == nil ? d.restos($0, entre: t) : [] } ?? []
            let peso = a.flatMap { $0.bloqueo == nil ? Listado.tamanoTotal($0.url).bytes : nil }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard let a else { self.avisar("No se puede desinstalar", "«\(u.lastPathComponent)» no parece una app completa."); return }
                if let b = a.bloqueo { self.avisar("«\(a.nombre)» no se puede desinstalar desde aquí", b); return }
                self.presentar(HojaDesinstalar(m: ModeloDesinstalar(a, peso ?? 0, r), alto: max(380, (self.window?.contentView?.bounds.height ?? 700) - 60), hacer: { [weak self] e in self?.cerrarModal(); self?.desinstalar(a, e) }, cancelar: { [weak self] in self?.cerrarModal() }))
            }
        }
    }
    func desinstalar(_ a: AppInstalada, _ restos: [Resto]) {
        let abiertas = AppsAbiertas.de(a.url)
        guard abiertas.isEmpty else {
            let q = NSAlert(); q.messageText = "«\(a.nombre)» está abierta"; q.informativeText = "Hay que cerrarla antes de desinstalarla. Si tiene cambios sin guardar, te preguntará."
            q.addButton(withTitle: "Cerrar y continuar"); q.addButton(withTitle: "Cancelar")
            q.beginSheetModal(for: window!) { [weak self] in
                guard $0 == .alertFirstButtonReturn else { return }
                AppsAbiertas.cerrar(a.url) { si in
                    if si { self?.desinstalar(a, restos) } else { self?.avisar("«\(a.nombre)» sigue abierta", "No se ha desinstalado nada. Ciérrala y vuelve a intentarlo.") }
                }
            }
            return
        }
        let l = restos.map { (url: $0.url, id: $0.inodo) }, b = Entorno.desinstalador.l.biblioteca
        Operaciones.yo.lanzar("Desinstalando «\(a.nombre)»", { Entorno.motor.desinstalar((a.url, a.inodo), restos: l, biblioteca: b, trabajo: $0) }) { [weak self] r in
            self?.terminar("desinstalar \(a.nombre)", r, marcar: false)
            if r.pasos.contains(where: { if case let .papelera(o, _, _) = $0 { return o.path == a.url.path }; return false }) {
                Operaciones.yo.avisar("«\(a.nombre)» está en la Papelera", "\(r.pasos.count > 1 ? "Con \(Formato.plural(r.pasos.count - 1, "resto", "restos")). " : "")Puedes deshacerlo con ⌘Z.")
            }
        }
    }
    @objc func desinstalarSel(_ s: Any?) { if let e = activo.seleccion.first, e.ext == "app" { desinstalar(e.url) } }

    // MARK: Navegación y vista
    @objc func irAtras(_ s: Any?) { if seccion != nil { cerrarSeccion() } else { activo.atras() } }
    @objc func irAdelante(_ s: Any?) { activo.adelante() }
    @objc func subir(_ s: Any?) { activo.subir() }
    @objc func abrir(_ s: Any?) { activo.abrirSeleccion() }
    @objc func verIconos(_ s: Any?) { activo.cambiarModo(.iconos) }
    @objc func verLista(_ s: Any?) { activo.cambiarModo(.lista) }
    @objc func verColumnas(_ s: Any?) { activo.cambiarModo(.columnas) }
    @objc func alternarInfo(_ s: Any?) { Ajustes.yo.info.toggle() }
    @objc func alternarOcultos(_ s: Any?) { Ajustes.yo.ocultos.toggle() }
    @objc func iconosMayores(_ s: Any?) { Ajustes.yo.icono = min(144, Ajustes.yo.icono + 8) }
    @objc func iconosMenores(_ s: Any?) { Ajustes.yo.icono = max(48, Ajustes.yo.icono - 8) }
    @objc func ordenarPor(_ s: NSMenuItem) { if let o = Orden(rawValue: s.representedObject as? String ?? "") { activo.ordenar(o) } }
    @objc func alternarDoble(_ s: Any?) {
        if paneles.count == 1 {
            let p = Panel(activo.pestana.url, ventana: self)
            paneles.append(p); filaPaneles.addArrangedSubview(p)
            p.heightAnchor.constraint(equalTo: filaPaneles.heightAnchor).isActive = true
            activar(p)
        } else {
            let fuera = paneles.first { $0 !== activo }!
            paneles.removeAll { $0 === fuera }
            fuera.removeFromSuperview()
        }
        paneles.forEach { $0.activo = $0 === activo }
        refrescarBarra(); seleccionCambio(activo); activo.enfocar()
    }
    @objc func otroPanel(_ s: Any?) { if let p = paneles.first(where: { $0 !== activo }) { activar(p); p.enfocar() } }
    @objc func nuevaPestana(_ s: Any?) { cerrarSeccion(); activo.nuevaPestana() }
    @objc func cerrarPestana(_ s: Any?) { activo.pestanas.count > 1 ? activo.cerrarPestana(activo.indice) : window?.performClose(nil) }
    @objc func pestanaSiguiente(_ s: Any?) { activo.elegir((activo.indice + 1) % activo.pestanas.count) }
    @objc func pestanaAnterior(_ s: Any?) { activo.elegir((activo.indice + activo.pestanas.count - 1) % activo.pestanas.count) }
    @objc func irA(_ s: NSMenuItem) { if let u = s.representedObject as? URL { cerrarSeccion(); activo.ir(u) } }
    @objc func irACarpeta(_ s: Any?) {
        preguntar("Ir a la carpeta", "Escribe la ruta. Puedes empezar con «~».", activo.pestana.url.path, "Ir") { [weak self] t in
            let u = URL(fileURLWithPath: (t as NSString).expandingTildeInPath)
            var d: ObjCBool = false
            guard FileManager.default.fileExists(atPath: u.path, isDirectory: &d) else { self?.avisar("No existe esa carpeta.", t); return }
            self?.cerrarSeccion()
            d.boolValue ? self?.activo.ir(u) : self?.activo.ir(u.deletingLastPathComponent(), marcar: [u])
        }
    }
    @objc func enfocarBusqueda(_ s: Any?) { window?.makeFirstResponder(busqueda) }
    @objc private func buscar(_ s: Any?) { if let x = seccion { x.buscar(busqueda.stringValue) } else if busqueda.stringValue != activo.pestana.texto { activo.buscar(busqueda.stringValue) } }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.cancelOperation(_:)) { busqueda.stringValue = ""; buscar(nil); enfocarContenido(); return true }
        if s == #selector(NSResponder.insertNewline(_:)) || s == #selector(NSResponder.moveDown(_:)) { enfocarContenido(); return true }
        return false
    }

    // MARK: Operaciones
    /// Pregunta en la ventana qué hacer con un nombre repetido. Se llama desde el hilo de la operación.
    func resolutor(_ mover: Bool, _ varios: Bool) -> Motor.Resolver {
        var fija: Decision?
        return { [weak self] c in
            if let fija { return fija }
            var d = Decision.cancelar
            let s = DispatchSemaphore(value: 0)
            DispatchQueue.main.async {
                guard let w = self?.window, w.isVisible else { s.signal(); return }
                let a = NSAlert()
                a.messageText = "Ya existe «\(c.destino.lastPathComponent)» en «\(nombreCarpeta(c.destino.deletingLastPathComponent()))»"
                let x = Elemento(url: c.origen), y = Elemento(url: c.destino)
                let masNuevo = x.modificado > y.modificado ? "más reciente" : x.modificado < y.modificado ? "más antiguo" : "de la misma fecha"
                a.informativeText = "El que \(mover ? "mueves" : "copias") es \(masNuevo) (\(Formato.fecha(x.modificado))); el que ya está es del \(Formato.fecha(y.modificado)).\n\nSi eliges Reemplazar, el que ya está irá a la Papelera\(y.esCarpeta ? " con todo su contenido" : "")."
                for t in ["Conservar ambos", "Reemplazar", "Omitir", "Cancelar"] { a.addButton(withTitle: t) }
                a.buttons[3].keyEquivalent = "\u{1b}"
                if varios { a.showsSuppressionButton = true; a.suppressionButton?.title = "Hacer lo mismo con los demás" }
                a.beginSheetModal(for: w) { r in
                    d = [.alertFirstButtonReturn: .conservarAmbos, .alertSecondButtonReturn: .reemplazar, .alertThirdButtonReturn: .omitir][r] ?? .cancelar
                    if varios, a.suppressionButton?.state == .on { fija = d }
                    s.signal()
                }
            }
            s.wait()
            return d
        }
    }
    func terminar(_ nombre: String, _ r: Resultado, marcar: Bool = true) {
        Operaciones.yo.historial.anotar(nombre, r.pasos)
        for p in paneles { p.recargar(marcar: marcar && p === activo ? r.finales.filter { $0.deletingLastPathComponent().path == p.pestana.url.path } : []) }
        seccion?.recargar()
        informar(r.fallos)
    }
    func informar(_ f: [Fallo]) {
        guard !f.isEmpty else { return }
        let t = f.prefix(5).map { "«\($0.url.lastPathComponent)»: \($0.error.texto)" }.joined(separator: "\n") + (f.count > 5 ? "\n…y \(f.count - 5) más." : "")
        avisar(f.count == 1 ? "No se pudo completar con un elemento" : "No se pudo completar con \(f.count) elementos", t)
    }
    func avisar(_ t: String, _ d: String) {
        guard let w = window else { return }
        let a = NSAlert(); a.messageText = t; a.informativeText = d; a.alertStyle = .warning
        a.addButton(withTitle: "Aceptar"); a.beginSheetModal(for: w)
    }
    private func preguntar(_ t: String, _ d: String, _ inicial: String, _ boton: String, _ f: @escaping (String) -> Void) {
        guard let w = window else { return }
        let a = NSAlert(); a.messageText = t; a.informativeText = d
        a.addButton(withTitle: boton); a.addButton(withTitle: "Cancelar")
        let c = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24)); c.stringValue = inicial
        a.accessoryView = c; a.window.initialFirstResponder = c
        a.beginSheetModal(for: w) { if $0 == .alertFirstButtonReturn { let s = c.stringValue; DispatchQueue.main.async { f(s) } } }
    }

    func transferir(_ u: [URL], a d: URL, mover: Bool) {
        // Lo que se saca de la Papelera sigue su propio camino: puede hacer falta que lo mueva Finder.
        let dentro = u.filter(Entorno.enPapelera)
        if !dentro.isEmpty { sacar(dentro, a: d); let resto = u.filter { !Entorno.enPapelera($0) }; if !resto.isEmpty { transferir(resto, a: d, mover: mover) }; return }
        let m = Entorno.motor, r = resolutor(mover, u.count > 1)
        let otroDisco = mover && u.contains { Disco.volumen($0) != Disco.volumen(d) }
        Operaciones.yo.lanzar("\(mover ? "Moviendo" : "Copiando") \(Formato.plural(u.count, "elemento", "elementos"))\(otroDisco ? " a otro disco" : "")", { t in mover ? m.mover(u, a: d, trabajo: t, resolver: r) : m.copiar(u, a: d, trabajo: t, resolver: r) }) { [weak self] x in
            self?.terminar(mover ? "mover" : "copiar", x)
            guard mover else { return }
            let n = x.pasos.filter { if case let .papelera(o, _, _) = $0 { return u.contains { $0.path == o.path } }; return false }.count
            if n > 0 { Operaciones.yo.avisar(n == 1 ? "Movido a otro disco" : "Movidos a otro disco", "\(n == 1 ? "El original está" : "Los \(n) originales están") en la Papelera. El espacio se libera al vaciarla.") }
        }
    }
    private func sacar(_ u: [URL], a d: URL) {
        let r = resolutor(true, u.count > 1)
        Operaciones.yo.lanzar("Sacando de la Papelera", { t in
            let f = AccesoPapelera.fuente()
            return AccesoPapelera.restaurar(u.map { ($0, d.hijo($0.lastPathComponent)) }.map { x, a in (EnPapelera(leyendo: x, origen: Entorno.registro.origen(x)), a) }, f, t, r)
        }) { [weak self] in self?.terminar("sacar de la Papelera", $0) }
    }
    func recibirPromesas(_ p: [NSFilePromiseReceiver], a d: URL) {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("MiArchivos-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let cola = OperationQueue(); cola.maxConcurrentOperationCount = 1
        var urls: [URL] = [], quedan = p.reduce(0) { $0 + $1.fileTypes.count }, mal = 0
        for x in p {
            x.receivePromisedFiles(atDestination: tmp, options: [:], operationQueue: cola) { u, e in
                DispatchQueue.main.async {
                    if e == nil { urls.append(u) } else { mal += 1 }
                    quedan -= 1
                    guard quedan == 0 else { return }
                    if !urls.isEmpty { self.transferir(urls, a: d, mover: false) }
                    if mal > 0 { self.avisar("Algunos elementos no llegaron", "La otra app no entregó \(mal).") }
                }
            }
        }
    }
    func renombrar(_ e: Elemento, _ n: String) {
        let hacer = { [weak self] in
            let r = Entorno.motor.renombrar(e.url, a: n)
            self?.terminar("renombrar", r)
        }
        let a = (e.nombre as NSString).pathExtension, b = (n as NSString).pathExtension
        guard !e.esCarpeta, !a.isEmpty, a.lowercased() != b.lowercased(), Motor.problema(n) == nil, let w = window else { hacer(); return }
        let q = NSAlert()
        q.messageText = b.isEmpty ? "¿Quitar la extensión «.\(a)»?" : "¿Cambiar la extensión «.\(a)» por «.\(b)»?"
        q.informativeText = "Puede que el archivo se abra con otra app o deje de abrirse."
        q.addButton(withTitle: "Conservar «.\(a)»"); q.addButton(withTitle: b.isEmpty ? "Quitar" : "Usar «.\(b)»"); q.addButton(withTitle: "Cancelar")
        q.beginSheetModal(for: w) { [weak self] r in
            if r == .alertSecondButtonReturn { hacer() } else if r == .alertFirstButtonReturn {
                self?.terminar("renombrar", Entorno.motor.renombrar(e.url, a: ((n as NSString).deletingPathExtension) + "." + a))
            }
        }
    }
    func renombrarLote(_ s: [Elemento], regla: Regla = Regla()) {
        presentar(HojaRenombrar(m: ModeloLote(s.map { ($0.url, $0.esCarpeta) }, regla), hacer: { [weak self] c in
            self?.cerrarModal()
            Operaciones.yo.lanzar("Renombrando", { Entorno.motor.renombrarLote(c, trabajo: $0) }) { self?.terminar("renombrar", $0) }
        }, cancelar: { [weak self] in self?.cerrarModal() }))
    }
    @objc func renombrarSel(_ s: Any?) { activo.renombrarSeleccion() }
    @objc func nuevaCarpeta(_ s: Any?) {
        guard let d = activo.carpetaDestino else { NSSound.beep(); return }
        let r = Entorno.motor.crearCarpeta(en: d)
        terminar("crear carpeta", r)
        if let u = r.finales.first { activo.editarAlAparecer(u) }
    }
    @objc func aPapelera(_ s: Any?) {
        enviarAPapelera(activo.seleccion.map(\.url))
    }
    func enviarAPapelera(_ u: [URL]) {
        guard !u.isEmpty else { return }
        Operaciones.yo.lanzar("Moviendo a la Papelera", { Entorno.motor.enviarAPapelera(u, trabajo: $0) }) { [weak self] in self?.terminar("mover a la Papelera", $0) }
    }
    @objc func duplicar(_ s: Any?) {
        let e = activo.seleccion.map(\.url)
        guard let d = e.first?.deletingLastPathComponent() else { return }
        transferir(e, a: d, mover: false)
    }
    @objc func comprimir(_ s: Any?) {
        let u = activo.seleccion.map(\.url)
        guard let d = u.first?.deletingLastPathComponent() else { return }
        Operaciones.yo.lanzar("Comprimiendo \(Formato.plural(u.count, "elemento", "elementos"))", { Entorno.motor.comprimir(u, en: d, trabajo: $0) }) { [weak self] in self?.terminar("comprimir", $0) }
    }
    @objc func descomprimir(_ s: Any?) {
        for u in activo.seleccion.map(\.url) where Motor.esComprimido(u) {
            Operaciones.yo.lanzar("Descomprimiendo «\(u.lastPathComponent)»", { Entorno.motor.descomprimir(u, trabajo: $0) }) { [weak self] in self?.terminar("descomprimir", $0) }
        }
    }
    @objc func copy(_ s: Any?) {
        let u = activo.seleccion.map { $0.url as NSURL }
        guard !u.isEmpty else { return }
        Corte.yo.anular(); Corte.tablon.clearContents(); Corte.tablon.writeObjects(u)
    }
    /// Solo marca lo elegido; se mueve al pegar.
    @objc func cut(_ s: Any?) {
        let u = activo.seleccion.map(\.url)
        guard !u.isEmpty, u.allSatisfy(Corte.sePuede) else { NSSound.beep(); return }
        Corte.yo.cortar(u)
    }
    @objc func copiarRuta(_ s: Any?) {
        Corte.yo.anular(); Corte.tablon.clearContents()
        Corte.tablon.setString(activo.seleccion.map(\.url.path).joined(separator: "\n"), forType: .string)
    }
    private var pegables: [URL] { Corte.tablon.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [] }
@objc func paste(_ s: Any?) { if let d = activo.carpetaDestino { pegar(en: d, mover: false) } }
    @objc func pegarMoviendo(_ s: Any?) { if let d = activo.carpetaDestino { pegar(en: d, mover: true) } }
    /// Desde el clic derecho en una carpeta.
    @objc func pegarDentro(_ s: NSMenuItem) { if let d = s.representedObject as? URL { pegar(en: d, mover: false) } }
    private func pegar(en d: URL, mover: Bool) {
        let c = Corte.yo.vigente
        guard !c.isEmpty else { if !pegables.isEmpty { transferir(pegables, a: d, mover: mover) }; return }
        // Lo que ya está en esa carpeta no se mueve. Si es todo, el corte sigue pendiente.
        let destino = Vigilante.real(d.path), ir = c.filter { Vigilante.real($0.deletingLastPathComponent().path) != destino }
        guard !ir.isEmpty else { return }
        // El corte se gasta aquí: lo que se omita, se cancele o falle se queda en su sitio de siempre.
        Corte.yo.anular(vaciar: true)
        let hay = ir.filter(Disco.existe), faltan = ir.filter { !Disco.existe($0) }
        if !hay.isEmpty { transferir(hay, a: d, mover: true) }
        if !faltan.isEmpty { avisar(faltan.count == 1 ? "Un elemento cortado ya no está" : "\(faltan.count) elementos cortados ya no están", "Puede que se hayan movido, renombrado o eliminado:\n" + faltan.prefix(5).map { "«\($0.lastPathComponent)»" }.joined(separator: "\n")) }
    }
    @objc func alOtroPanel(_ s: NSMenuItem) {
        guard let o = paneles.first(where: { $0 !== activo }), let d = o.carpetaDestino, !activo.seleccion.isEmpty else { return }
        transferir(activo.seleccion.map(\.url), a: d, mover: s.tag == 1)
    }
    @objc func deshacer(_ s: Any?) { volver(false) }
    @objc func rehacer(_ s: Any?) { volver(true) }
    private func volver(_ otra: Bool) {
        if let t = window?.firstResponder as? NSTextView, let u = t.undoManager { otra ? u.redo() : u.undo(); return }
        let h = Operaciones.yo.historial
        guard let e = h.sacar(rehacer: otra) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let v = Entorno.motor.deshacer(e.pasos)
            DispatchQueue.main.async {
                h.cerrar(e, v, rehacer: otra)
                for p in self.paneles { p.recargar(marcar: p === self.activo ? v.tocados.filter { $0.deletingLastPathComponent().path == p.pestana.url.path } : []) }
                self.seccion?.recargar()
                self.informar(v.fallos)
            }
        }
    }
    @objc func alternarEtiqueta(_ s: NSMenuItem) {
        guard let n = s.representedObject as? String else { return }
        let e = activo.seleccion
        let poner = !e.allSatisfy { $0.etiquetas.contains(n) }
        var f: [Fallo] = []
        for x in e {
            do { try Etiquetas.poner(x.etiquetas.filter { $0 != n } + (poner ? [n] : []), en: x.url) }
            catch { f.append(Fallo(url: x.url, error: ErrorArchivos("No se pudo cambiar la etiqueta."))) }
        }
        activo.recargar(marcar: e.map(\.url)); informar(f)
    }
    func expulsar(_ u: URL) {
        ((NSApp.delegate as? App)?.ventanas ?? [self]).forEach { $0.previa.soltar(u) }
        DispatchQueue.global().async {
            var fallo = false
            // Quien estuviera leyendo un archivo del disco puede tardar un momento en cerrarlo.
            for i in 0..<20 {
                if i > 0 { Thread.sleep(forTimeInterval: 0.5) }
                do { try NSWorkspace.shared.unmountAndEjectDevice(at: u); fallo = false; break } catch { fallo = true }
            }
            if fallo { DispatchQueue.main.async { self.avisar("No se pudo expulsar el disco", "Puede que alguna app lo esté usando.") } }
        }
    }
    @objc func anadirFavorito(_ s: Any?) {
        let c = activo.seleccion.filter(\.esCarpeta).map(\.url), n = c.isEmpty ? [activo.pestana.url] : c
        Ajustes.yo.favoritos += n.filter { u in !Ajustes.yo.favoritos.contains { $0.path == u.path } }
    }
    /// Siempre Finder: `main` fija su visor para esta app.
    @objc func mostrarEnFinder(_ s: Any?) {
        let u = activo.seleccion.map(\.url)
        if !u.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(u) } else if !activo.pestana.usaSpotlight { NSWorkspace.shared.open([activo.pestana.url], withApplicationAt: Predeterminada.urlFinder, configuration: NSWorkspace.OpenConfiguration()) }
    }
    @objc func mostrarAjustes(_ s: Any?) { Predeterminada.yo.mirar(); presentar(HojaAjustes(alto: max(300, (window?.contentView?.bounds.height ?? 700) - 60), cerrar: { [weak self] in self?.cerrarModal() })) }

    // MARK: Menú contextual
    func menuContextual(_ p: Panel) -> NSMenu {
        activar(p)
        let m = NSMenu(), s = p.seleccion
        func item(_ t: String, _ a: Selector, _ k: String = "", _ mod: NSEvent.ModifierFlags = .command, tag: Int = 0) {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = mod; i.target = self; i.tag = tag; m.addItem(i)
        }
        if s.isEmpty {
            item("Carpeta nueva", #selector(nuevaCarpeta)); item("Pegar", #selector(paste)); m.addItem(.separator())
            item("Añadir a favoritos", #selector(anadirFavorito)); item("Mostrar en Finder", #selector(mostrarEnFinder)); return m
        }
        item("Abrir", #selector(abrir))
        if s.count == 1, let e = s.first, !e.esCarpeta {
            let sub = NSMenu()
            for a in NSWorkspace.shared.urlsForApplications(toOpen: e.url).prefix(12) {
                let i = MenuCierre(FileManager.default.displayName(atPath: a.path)) { NSWorkspace.shared.open([e.url], withApplicationAt: a, configuration: .init()) }
                let ic = NSWorkspace.shared.icon(forFile: a.path); ic.size = NSSize(width: 16, height: 16); i.image = ic
                sub.addItem(i)
            }
            if sub.numberOfItems > 0 { let i = NSMenuItem(title: "Abrir con", action: nil, keyEquivalent: ""); i.submenu = sub; m.addItem(i) }
        }
        item("Vista Rápida", #selector(vistaRapida))
        m.addItem(.separator())
        item("Mover a la Papelera", #selector(aPapelera))
        if s.count == 1, s[0].ext == "app" { item("Desinstalar…", #selector(desinstalarSel)) }
        m.addItem(.separator())
        item(s.count > 1 ? "Renombrar \(s.count) elementos…" : "Renombrar", #selector(renombrarSel))
        item("Duplicar", #selector(duplicar)); item("Cortar", #selector(cut(_:))); item("Copiar", #selector(copy(_:))); item("Copiar ruta", #selector(copiarRuta))
        if s.count == 1, s[0].esCarpeta { item("Pegar en «\(s[0].visible)»", #selector(pegarDentro)); m.items.last!.representedObject = s[0].url }
        if paneles.count > 1 { item("Copiar al otro panel", #selector(alOtroPanel)); item("Mover al otro panel", #selector(alOtroPanel), tag: 1) }
        m.addItem(.separator())
        item("Comprimir", #selector(comprimir))
        if s.contains(where: { Motor.esComprimido($0.url) }) { item("Descomprimir", #selector(descomprimir)) }
        m.addItem(.separator())
        let et = NSMenuItem(title: "Etiquetas", action: nil, keyEquivalent: ""); et.submenu = NSMenu()
        for (n, c) in Entorno.etiquetas {
            let i = NSMenuItem(title: n, action: #selector(alternarEtiqueta), keyEquivalent: ""); i.target = self; i.representedObject = n
            i.state = s.allSatisfy { $0.etiquetas.contains(n) } ? .on : .off
            i.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?.withSymbolConfiguration(.init(paletteColors: [c]))
            et.submenu!.addItem(i)
        }
        m.addItem(et)
        if s.contains(where: \.esCarpeta) { item("Añadir a favoritos", #selector(anadirFavorito)) }
        item("Información", #selector(mostrarInfo)); item("Mostrar en Finder", #selector(mostrarEnFinder))
        return m
    }
    @objc func mostrarInfo(_ s: Any?) { Ajustes.yo.info = true }

    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        guard modal == nil, window?.attachedSheet == nil else { return false }
        if let s = seccion {
            // Los paneles están ocultos: nada puede actuar sobre lo que tengan seleccionado.
            switch i.action {
            case #selector(deshacer), #selector(rehacer): break
            case #selector(vistaRapida): return !(window?.firstResponder is NSTextView) && !s.paraVer.isEmpty
            case #selector(irAtras), #selector(irA), #selector(irACarpeta), #selector(nuevaPestana), #selector(enfocarBusqueda), #selector(mostrarAjustes), #selector(verPapelera), #selector(verAplicaciones): return true
            default: return false
            }
        }
        let editando = window?.firstResponder is NSTextView, haySel = !activo.seleccion.isEmpty
        switch i.action {
        case #selector(deshacer), #selector(rehacer):
            let otra = i.action == #selector(rehacer), t = otra ? "Rehacer" : "Deshacer"
            if editando { i.title = t; return true }
            let e = otra ? Operaciones.yo.historial.deshechas.last : Operaciones.yo.historial.hechas.last
            i.title = e.map { "\(t) \($0.nombre)" } ?? t
            return e != nil
        // Escribiendo un nombre o una búsqueda, estas teclas son del texto.
        case #selector(aPapelera), #selector(abrir), #selector(duplicar), #selector(comprimir), #selector(vistaRapida), #selector(renombrarSel), #selector(copiarRuta), #selector(copy(_:)):
            return haySel && !editando
        case #selector(cut(_:)): return haySel && !editando && activo.seleccion.prefix(200).allSatisfy { Corte.sePuede($0.url) }
        case #selector(pegarDentro): return !editando && !pegables.isEmpty
        case #selector(mostrarEnFinder): return haySel || !activo.pestana.usaSpotlight
        case #selector(desinstalarSel): return !editando && activo.seleccion.count == 1 && activo.seleccion[0].ext == "app"
        case #selector(alOtroPanel): return haySel && !editando && paneles.count > 1 && paneles.first { $0 !== activo }?.carpetaDestino != nil
        case #selector(descomprimir): return !editando && activo.seleccion.contains { Motor.esComprimido($0.url) }
        case #selector(paste(_:)), #selector(pegarMoviendo): return !editando && activo.carpetaDestino != nil && !pegables.isEmpty
        case #selector(nuevaCarpeta): return activo.carpetaDestino != nil
        case #selector(subir), #selector(irAtras), #selector(irAdelante):
            if editando { return false }
            return i.action == #selector(subir) ? activo.pestana.url.path != "/" : i.action == #selector(irAtras) ? !activo.pestana.atras.isEmpty : !activo.pestana.adelante.isEmpty
        case #selector(verIconos): i.state = activo.pestana.modo == .iconos ? .on : .off
        case #selector(verLista): i.state = activo.pestana.modo == .lista ? .on : .off
        case #selector(verColumnas): i.state = activo.pestana.modo == .columnas ? .on : .off
        case #selector(alternarDoble): i.state = paneles.count > 1 ? .on : .off
        case #selector(otroPanel): return paneles.count > 1
        case #selector(alternarInfo): i.state = Ajustes.yo.info ? .on : .off
        case #selector(alternarOcultos): i.state = Ajustes.yo.ocultos ? .on : .off
        case #selector(ordenarPor): i.state = i.representedObject as? String == activo.pestana.orden.rawValue ? .on : .off
        case #selector(pestanaSiguiente), #selector(pestanaAnterior): return activo.pestanas.count > 1
        default: break
        }
        return true
    }

    // MARK: Vista Rápida
    @objc func vistaRapida(_ s: Any?) {
        guard let q = QLPreviewPanel.shared() else { return }
        if q.isVisible { q.orderOut(nil); return }
        if let s = seccion, !s.puedeVer() { return }
        guard !loVisto.isEmpty else { return }
        previsual = loVisto
        q.makeKeyAndOrderFront(nil)
    }
    private var loVisto: [Elemento] { seccion?.paraVer ?? activo.seleccion }
    func seccionCambio() {
        guard !Entorno.captura, QLPreviewPanel.sharedPreviewPanelExists(), let q = QLPreviewPanel.shared(), q.isVisible, q.dataSource === self else { return }
        previsual = loVisto; q.reloadData()
    }
    override func acceptsPreviewPanelControl(_ p: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ p: QLPreviewPanel!) { previsual = loVisto; p.dataSource = self; p.delegate = self }
    override func endPreviewPanelControl(_ p: QLPreviewPanel!) { p.dataSource = nil; p.delegate = nil; ParaVer.limpiar() }
    func numberOfPreviewItems(in p: QLPreviewPanel!) -> Int { previsual.count }
    func previewPanel(_ p: QLPreviewPanel!, previewItemAt i: Int) -> QLPreviewItem! { previsual.indices.contains(i) ? ParaVer.de(previsual[i]) : nil }
    func previewPanel(_ p: QLPreviewPanel!, handle e: NSEvent!) -> Bool {
        guard e.type == .keyDown, [123, 124, 125, 126].contains(e.keyCode), previsual.count <= 1 else { return false }
        (seccion?.tabla ?? activo.vista.principal).keyDown(with: e)
        return true
    }
    func previewPanel(_ p: QLPreviewPanel!, sourceFrameOnScreenFor i: QLPreviewItem!) -> NSRect {
        guard seccion == nil, let u = (i as? ParaVer)?.original ?? i?.previewItemURL, let e = activo.seleccion.first(where: { $0.url.path == u.path }), let (v, r) = activo.vista.marcoImagen(e), let w = window else { return .zero }
        return w.convertToScreen(v.convert(r, to: nil))
    }
}
