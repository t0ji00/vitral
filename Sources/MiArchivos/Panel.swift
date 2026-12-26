import AppKit
import Nucleo

enum ModoVista: String, CaseIterable {
    case iconos, lista, columnas
    var simbolo: String { ["iconos": "square.grid.2x2", "lista": "list.bullet", "columnas": "rectangle.split.3x1"][rawValue]! }
    var titulo: String { ["iconos": "Como iconos", "lista": "Como lista", "columnas": "Como columnas"][rawValue]! }
}

final class Pestana {
    var url: URL
    var atras: [URL] = [], adelante: [URL] = []
    var modo: ModoVista
    var orden: Orden, ascendente: Bool
    var texto = ""
    /// Buscar con Spotlight en todo el Mac, en vez de filtrar la carpeta.
    var todo = false
    /// Mostrando los elementos con esta etiqueta.
    var etiqueta: String?
    var seleccion = Set<String>()
    init(_ u: URL) {
        url = u
        let d = Ajustes.almacen
        modo = ModoVista(rawValue: d.string(forKey: "modo") ?? "") ?? .iconos
        orden = Orden(rawValue: d.string(forKey: "orden") ?? "") ?? .nombre
        ascendente = d.object(forKey: "ascendente") as? Bool ?? true
    }
    var guardable: [String: Any] { ["ruta": url.path, "modo": modo.rawValue, "orden": orden.rawValue, "asc": ascendente] }
    convenience init?(_ d: [String: Any]) {
        guard let r = d["ruta"] as? String, r.hasPrefix("/") else { return nil }
        self.init(URL(fileURLWithPath: r))
        if let m = ModoVista(rawValue: d["modo"] as? String ?? "") { modo = m }
        if let o = Orden(rawValue: d["orden"] as? String ?? "") { orden = o }
        ascendente = d["asc"] as? Bool ?? ascendente
    }
    var titulo: String { etiqueta.map { "Etiqueta \($0)" } ?? nombreCarpeta(url) }
    var usaSpotlight: Bool { etiqueta != nil || (todo && !texto.isEmpty) }
}

func nombreCarpeta(_ u: URL) -> String {
    if let r = Entorno.raiz, r.path == u.path { return "Disco de prueba" }
    return FileManager.default.displayName(atPath: u.path)
}

/// Un panel de la ventana: pestañas, ruta y contenido.
final class Panel: NSView {
    static let tiposArrastre: [NSPasteboard.PasteboardType] = [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) }

    weak var ventana: Ventana?
    private(set) var pestanas: [Pestana]
    private(set) var indice = 0
    var pestana: Pestana { pestanas[indice] }
    var activo = true { didSet { tarjeta.resaltada = activo && (ventana?.paneles.count ?? 1) > 1; if activo != oldValue { vista.repintarSeleccion(); barra.needsDisplay = true } } }
    var fuerte: Bool { activo && (Entorno.captura || window?.isKeyWindow ?? false) }
    var escribiendoTipo: Bool { false }

    private let tarjeta = Tarjeta()
    private let barra = BarraPestanas()
    private let ruta = BarraRuta()
    private let ambito = NSStackView()
    private let estado = etiqueta("", Tema.redonda(11, .medium), Tema.secundario)
    private let aviso = etiqueta("", Tema.redonda(13, .medium), Tema.secundario)
    private let hueco = NSView()
    private lazy var lista = VistaLista(self)
    private lazy var iconos = VistaIconos(self)
    private lazy var columnas = VistaColumnas(self)
    private(set) var vista: VistaElementos!

    private var todos: [Elemento] = []
    private(set) var visibles: [Elemento] = []
    /// Carpeta a la que pertenecen `todos`; nil si son resultados o no se ha leído.
    private var leida: String?
    private var gen = 0
    private var porMarcar: Set<String>?
    private let vigilante = Vigilante()
    private let buscador = Buscador()
    private var editor: EditorNombre?
    private var recargaPendiente = false
    /// Para medir: se llama cuando una carga termina de verse.
    var alMostrar: (() -> Void)?

    convenience init(_ u: URL, ventana v: Ventana) { self.init([Pestana(u)], 0, ventana: v) }
    var guardable: [String: Any] { ["pestanas": pestanas.map(\.guardable), "indice": indice] }
    init(_ lista: [Pestana], _ i: Int, ventana v: Ventana) {
        pestanas = lista
        indice = lista.indices.contains(i) ? i : 0
        ventana = v
        super.init(frame: .zero)
        tarjeta.llenar(self)
        barra.panel = self; ruta.panel = self
        aviso.alignment = .center; aviso.maximumNumberOfLines = 3; aviso.cell?.usesSingleLineMode = false; aviso.lineBreakMode = .byWordWrapping
        ambito.orientation = .horizontal; ambito.spacing = 6; ambito.isHidden = true
        let pila = NSStackView(views: [barra, ruta, ambito, hueco, estado])
        pila.orientation = .vertical; pila.spacing = 4; pila.alignment = .leading; pila.distribution = .fill
        pila.setCustomSpacing(7, after: hueco)
        pila.llenar(tarjeta, NSEdgeInsets(top: 8, left: 0, bottom: 8, right: 0))
        for x in [barra, ruta] as [NSView] {
            x.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([x.leadingAnchor.constraint(equalTo: tarjeta.leadingAnchor, constant: 8), x.trailingAnchor.constraint(equalTo: tarjeta.trailingAnchor, constant: -8), x.heightAnchor.constraint(equalToConstant: 28)])
        }
        ambito.leadingAnchor.constraint(equalTo: tarjeta.leadingAnchor, constant: 14).isActive = true
        hueco.translatesAutoresizingMaskIntoConstraints = false
        hueco.widthAnchor.constraint(equalTo: tarjeta.widthAnchor, constant: -4).isActive = true
        hueco.leadingAnchor.constraint(equalTo: tarjeta.leadingAnchor, constant: 2).isActive = true
        hueco.setContentHuggingPriority(.init(1), for: .vertical)
        estado.leadingAnchor.constraint(equalTo: tarjeta.leadingAnchor, constant: 16).isActive = true
        estado.widthAnchor.constraint(lessThanOrEqualTo: tarjeta.widthAnchor, constant: -24).isActive = true
        tarjeta.addSubview(aviso)
        NSLayoutConstraint.activate([aviso.centerXAnchor.constraint(equalTo: hueco.centerXAnchor), aviso.centerYAnchor.constraint(equalTo: hueco.centerYAnchor), aviso.widthAnchor.constraint(lessThanOrEqualTo: hueco.widthAnchor, constant: -40)])
        vigilante.alCambiar = { [weak self] in self?.cambiaron($0) }
        buscador.alTerminar = { [weak self] in self?.recibir($0) }
        ponerVista()
        cargar(arriba: true)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Pestañas y navegación
    func activar() { ventana?.activar(self) }
    func enfocar() { window?.makeFirstResponder(vista.principal) }
    override func mouseDown(with e: NSEvent) { activar(); enfocar() }

    func nuevaPestana(_ u: URL? = nil) {
        guardarSeleccion()
        let p = Pestana(u ?? pestana.url)
        p.modo = pestana.modo; p.orden = pestana.orden; p.ascendente = pestana.ascendente
        pestanas.insert(p, at: indice + 1)
        elegir(indice + 1, guardar: false)
    }
    func elegir(_ i: Int, guardar: Bool = true) {
        guard pestanas.indices.contains(i) else { return }
        if guardar { guardarSeleccion() }
        indice = i
        porMarcar = pestana.seleccion
        ponerVista()
        cargar(arriba: true)
        ventana?.refrescarBarra()
    }
    func cerrarPestana(_ i: Int) {
        guard pestanas.count > 1, pestanas.indices.contains(i) else { return }
        pestanas.remove(at: i)
        if i < indice || indice >= pestanas.count { indice = max(0, indice - 1) }
        elegir(indice, guardar: false)
    }
    private func guardarSeleccion() { pestana.seleccion = Set(vista.seleccion.map(\.url.path)) }

    func ir(_ u: URL, marcar: [URL] = []) {
        guard Entorno.permitida(u) else { NSSound.beep(); return }
        if u.path != pestana.url.path || pestana.etiqueta != nil {
            pestana.atras.append(pestana.url); if pestana.atras.count > 100 { pestana.atras.removeFirst() }
            pestana.adelante = []
        }
        entrar(u, marcar: Set(marcar.map(\.path)))
    }
    private func entrar(_ u: URL, marcar: Set<String>) {
        cerrarEditor()
        pestana.url = u
        pestana.texto = ""; pestana.etiqueta = nil; pestana.todo = false
        porMarcar = marcar
        ponerVista()
        cargar(arriba: true)
        ventana?.refrescarBarra()
        Ajustes.yo.anotarReciente(u)
    }
    /// Muestra una carpeta pedida desde fuera: usa la pestaña que ya la tenga o abre otra.
    func mostrarEnPestana(_ u: URL, marcar: [URL] = []) {
        guard Entorno.permitida(u) else { NSSound.beep(); return }
        if let i = pestanas.firstIndex(where: { $0.url.path == u.path && $0.etiqueta == nil && $0.texto.isEmpty }) {
            pestanas[i].seleccion = Set(marcar.map(\.path))
            elegir(i, guardar: false)
        } else {
            guardarSeleccion()
            let p = Pestana(u)
            p.seleccion = Set(marcar.map(\.path))
            pestanas.append(p)
            elegir(pestanas.count - 1, guardar: false)
        }
        Ajustes.yo.anotarReciente(u)
    }
    func atras() { guard let u = pestana.atras.popLast() else { return }; pestana.adelante.append(pestana.url); entrar(u, marcar: [pestana.url.path]) }
    func adelante() { guard let u = pestana.adelante.popLast() else { return }; pestana.atras.append(pestana.url); entrar(u, marcar: []) }
    func subir() {
        let u = pestana.url
        guard u.path != "/", u.path != Entorno.raiz?.path else { return }
        ir(u.deletingLastPathComponent(), marcar: [u])
    }
    func verEtiqueta(_ n: String) {
        cerrarEditor()
        pestana.atras.append(pestana.url); pestana.adelante = []
        pestana.etiqueta = n; pestana.texto = ""
        ponerVista(); cargar(arriba: true); ventana?.refrescarBarra()
    }
    /// En columnas, la carpeta actual es la última que se abre; no cuenta como navegación.
    func columnaActual(_ u: URL) {
        guard pestana.url.path != u.path else { return }
        pestana.url = u
        vigilante.vigilar(columnas.carpetas)
        refrescarRotulos(); ventana?.refrescarBarra()
    }

    func cambiarModo(_ m: ModoVista) {
        guard m != pestana.modo else { return }
        guardarSeleccion(); porMarcar = pestana.seleccion
        pestana.modo = m
        Ajustes.almacen.set(m.rawValue, forKey: "modo")
        ponerVista(); cargar(arriba: false); enfocar()
        ventana?.refrescarBarra()
    }
    func ordenar(_ o: Orden) {
        if pestana.orden == o { pestana.ascendente.toggle() } else { pestana.orden = o; pestana.ascendente = o == .nombre || o == .tipo }
        Ajustes.almacen.set(o.rawValue, forKey: "orden"); Ajustes.almacen.set(pestana.ascendente, forKey: "ascendente")
        cargar(arriba: false)
    }
    func buscar(_ t: String) {
        pestana.texto = t
        ponerVista()
        if pestana.usaSpotlight || vista === columnas || leida != pestana.url.path { cargar(arriba: true) } else { filtrar(arriba: true) }
    }
    func ambitoTodo(_ t: Bool) { pestana.todo = t; ponerVista(); cargar(arriba: true) }

    private func ponerVista() {
        cerrarEditor()
        let v: VistaElementos
        // Los resultados de una búsqueda no caben en columnas: se ven como lista.
        if pestana.usaSpotlight || (pestana.modo == .columnas && !pestana.texto.isEmpty) { v = lista } else {
            switch pestana.modo { case .iconos: v = iconos; case .lista: v = lista; case .columnas: v = columnas }
        }
        if v === lista { lista.conUbicacion = pestana.usaSpotlight }
        ambito.isHidden = pestana.texto.isEmpty
        if !ambito.isHidden {
            ambito.arrangedSubviews.forEach { $0.removeFromSuperview() }
            ambito.addArrangedSubview(etiqueta("Buscar en:", Tema.redonda(11.5), Tema.secundario))
            for (t, g) in [("«\(nombreCarpeta(pestana.url))»", false), (Entorno.pruebas ? "Todo el disco de prueba" : "Todo el Mac", true)] {
                ambito.addArrangedSubview(BotonTexto(t, activo: pestana.todo == g) { [weak self] in self?.ambitoTodo(g) })
            }
        }
        guard v !== vista else { return }
        let conFoco = window?.firstResponder === vista?.principal
        vista?.removeFromSuperview()
        vista = v
        v.llenar(hueco)
        if conFoco { enfocar() }
    }

    // MARK: Carga
    func cargar(arriba: Bool) {
        refrescarRotulos()
        gen += 1
        leida = nil
        if pestana.usaSpotlight {
            vigilante.parar()
            avisar("Buscando…")
            if arriba { visibles = []; vista.mostrar([], seleccion: [], arriba: true) }
            buscador.buscar(texto: pestana.texto, etiqueta: pestana.etiqueta)
            return
        }
        buscador.parar()
        if vista === columnas {
            avisar(nil)
            let m = porMarcar; porMarcar = nil
            if columnas.columnas.last?.url.path == pestana.url.path { columnas.recargar(nil, marcar: m?.isEmpty == false ? m : nil) } else {
                columnas.ir(pestana.url)
                if let m, !m.isEmpty { columnas.recargar(nil, marcar: m) }
            }
            vigilante.vigilar(columnas.carpetas)
            seleccionCambio()
            return
        }
        vigilante.vigilar([pestana.url])
        leer(arriba: arriba)
    }
    private func leer(arriba: Bool) {
        let g = gen, u = pestana.url, oc = Ajustes.yo.ocultos, cp = Ajustes.yo.carpetasPrimero, o = pestana.orden, a = pestana.ascendente
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { Listado.ordenar(try Listado.leer(u, ocultos: oc), por: o, ascendente: a, carpetasPrimero: cp) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.gen == g else { return }
                switch r {
                case let .success(l): self.todos = l; self.leida = u.path; self.filtrar(arriba: arriba)
                case .failure(let e):
                    self.todos = []; self.leida = nil; self.filtrar(arriba: true)
                    let c = (e as NSError).code
                    self.avisar(c == NSFileReadNoPermissionError ? "No hay permiso para ver esta carpeta.\nPuedes darlo en Ajustes del Sistema › Privacidad y seguridad › Archivos y carpetas."
                        : c == NSFileReadNoSuchFileError ? "Esta carpeta ya no existe." : "No se pudo leer la carpeta.")
                }
            }
        }
    }
    private func filtrar(arriba: Bool) {
        let marcas = porMarcar ?? (arriba ? [] : Set(vista.seleccion.map(\.url.path)))
        let revelar = porMarcar?.isEmpty == false
        porMarcar = nil
        visibles = pestana.texto.isEmpty ? todos : Listado.filtrar(todos, pestana.texto)
        avisar(visibles.isEmpty ? (pestana.texto.isEmpty ? "Carpeta vacía" : "Nada coincide con «\(pestana.texto)»") : nil)
        vista.mostrar(visibles, seleccion: marcas, arriba: arriba && !revelar)
        if revelar { vista.seleccionar(marcas, revelar: true) }
        seleccionCambio()
        if let f = alMostrar { alMostrar = nil; f() }
    }
    private func recibir(_ urls: [URL]) {
        let g = gen, o = pestana.orden, a = pestana.ascendente, cp = Ajustes.yo.carpetasPrimero
        DispatchQueue.global(qos: .userInitiated).async {
            let l = Listado.ordenar(urls.map(Elemento.init), por: o, ascendente: a, carpetasPrimero: cp)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.gen == g, self.pestana.usaSpotlight else { return }
                self.todos = l; self.visibles = l; self.leida = nil
                self.avisar(l.isEmpty ? "Sin resultados" : nil)
                self.vista.mostrar(l, seleccion: [], arriba: true)
                self.seleccionCambio()
            }
        }
    }
    private func cambiaron(_ urls: [URL]) {
        // Mientras se edita un nombre no se recarga: la celda desaparecería bajo el campo.
        if editor != nil { recargaPendiente = true; return }
        if vista === columnas { columnas.recargar(urls) } else if !pestana.usaSpotlight { gen += 1; leer(arriba: false) }
    }
    /// Vuelve a leer y deja marcado lo que se acaba de crear o mover.
    func recargar(marcar: [URL] = []) {
        if !marcar.isEmpty { porMarcar = Set(marcar.map(\.path)) }
        gen += 1
        if vista === columnas { columnas.recargar(nil, marcar: porMarcar); porMarcar = nil } else if pestana.usaSpotlight { cargar(arriba: false) } else { leer(arriba: false) }
    }
    private func avisar(_ s: String?) { aviso.stringValue = s ?? ""; aviso.isHidden = s == nil }

    func refrescarRotulos() { barra.refrescar(); ruta.refrescar() }
    func seleccionCambio() {
        let s = vista.seleccion
        let n = vista === columnas ? (columnas.columnas.last?.lista.count ?? 0) : visibles.count
        if s.isEmpty {
            var t = Formato.plural(n, "elemento", "elementos")
            if let d = Entorno.pruebas ? 193_000_000_000 : Motor.espacioLibre(pestana.url) { t += " · \(Formato.bytes(d)) disponibles" }
            estado.stringValue = t
        } else {
            let b = s.reduce(Int64(0)) { $0 + ($1.esCarpeta || $1.esPaquete ? 0 : $1.tamano) }
            estado.stringValue = "\(Formato.plural(s.count, "seleccionado", "seleccionados")) de \(n.formatted(.number.locale(Locale(identifier: "es"))))" + (b > 0 ? " · \(Formato.bytes(b))" : "")
        }
        ventana?.seleccionCambio(self)
    }

    // MARK: Acciones
    var seleccion: [Elemento] { vista.seleccion }
    /// Carpeta donde caen lo pegado y lo soltado. En resultados de búsqueda no hay ninguna.
    var carpetaDestino: URL? { pestana.usaSpotlight ? nil : pestana.url }

    func abrirSeleccion() {
        let s = seleccion
        let carpetas = s.filter { $0.esCarpeta || ($0.esEnlace && esCarpetaReal($0.url)) }
        if s.count == 1, let c = carpetas.first { ir(c.esEnlace ? c.url.resolvingSymlinksInPath() : c.url); return }
        for c in carpetas { nuevaPestana(c.url) }
        for e in s where !carpetas.contains(e) { NSWorkspace.shared.open(e.url) }
    }
    private func esCarpetaReal(_ u: URL) -> Bool {
        let v = try? u.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return v?.isDirectory == true && v?.isPackage != true
    }

    func renombrarSeleccion() {
        let s = seleccion
        guard let e = s.first else { return }
        if s.count > 1 { ventana?.renombrarLote(s); return }
        editar(e)
    }
    func editar(_ e: Elemento) {
        cerrarEditor()
        guard let (doc, r) = vista.marcoNombre(e) else { return }
        let ed = EditorNombre(e.nombre.replacingOccurrences(of: ":", with: "/"), esCarpeta: e.esCarpeta, marco: r, centrado: vista === iconos) { [weak self] n in
            guard let self else { return }
            self.editor = nil
            self.enfocar()
            if let n { self.ventana?.renombrar(e, n) }
            if self.recargaPendiente { self.recargaPendiente = false; self.recargar() }
        }
        editor = ed
        doc.addSubview(ed)
    }
    func cerrarEditor() { if let e = editor { editor = nil; e.removeFromSuperview() } }
    /// Edita el nombre en cuanto el elemento aparezca en la vista.
    func editarAlAparecer(_ u: URL, intentos: Int = 20) {
        if let e = seleccion.first(where: { $0.url.path == u.path }) { editar(e); return }
        guard intentos > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.editarAlAparecer(u, intentos: intentos - 1) }
    }

    func menuContextual() -> NSMenu { ventana?.menuContextual(self) ?? NSMenu() }

    // MARK: Soltar
    func operacion(_ i: NSDraggingInfo, _ d: URL) -> NSDragOperation {
        let urls = i.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let m = i.draggingSourceOperationMask
        if urls.isEmpty { return i.draggingPasteboard.canReadObject(forClasses: [NSFilePromiseReceiver.self]) ? .copy : [] }
        if urls.contains(where: { $0.path == d.path }) { return [] }
        let copiar = m == .copy || !m.contains(.move) && !m.contains(.generic) && m.contains(.copy)
        if !copiar, urls.allSatisfy({ $0.deletingLastPathComponent().path == d.path }) { return [] }
        if copiar { return .copy }
        if m.contains(.move) || m.contains(.generic) {
            // Como Finder: en el mismo disco se mueve, entre discos se copia; con ⌘ se mueve siempre.
            let mismo = Disco.volumen(urls[0]) == Disco.volumen(d)
            return mismo || NSEvent.modifierFlags.contains(.command) || !m.contains(.copy) ? .move : .copy
        }
        return []
    }
    func soltar(_ i: NSDraggingInfo, _ d: URL) -> Bool {
        let op = operacion(i, d)
        guard op != [] else { return false }
        activar()
        let urls = i.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !urls.isEmpty { ventana?.transferir(urls, a: d, mover: op == .move); return true }
        guard let prom = i.draggingPasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !prom.isEmpty else { return false }
        ventana?.recibirPromesas(prom, a: d)
        return true
    }
}

/// Botón pequeño de texto en cápsula.
final class BotonTexto: NSButton {
    private let f: () -> Void
    private let activo: Bool
    init(_ t: String, activo: Bool, _ f: @escaping () -> Void) {
        self.f = f; self.activo = activo
        super.init(frame: .zero)
        isBordered = false
        attributedTitle = NSAttributedString(string: t, attributes: [.font: Tema.redonda(11.5, .semibold), .foregroundColor: activo ? Tema.sobreAcento : Tema.texto])
        target = self; action = #selector(pulsar)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func pulsar() { f() }
    override var intrinsicContentSize: NSSize { let s = attributedTitle.size(); return NSSize(width: ceil(s.width) + 20, height: 22) }
    override func draw(_ r: NSRect) {
        Tarjeta.pildora(bounds, 11, apagada: !activo)
        let s = attributedTitle.size()
        attributedTitle.draw(at: NSPoint(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2))
    }
}

/// Tira de pestañas en forma de píldora.
final class BarraPestanas: NSView {
    weak var panel: Panel?
    private var marcos: [NSRect] = []
    private var mas = NSRect.zero
    private var raton: NSPoint?
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityRole(.tabGroup); setAccessibilityLabel("Pestañas")
    }
    required init?(coder: NSCoder) { fatalError() }
    func refrescar() { needsDisplay = true }
    private func calcular() {
        guard let n = panel?.pestanas.count, n > 0 else { return }
        let w = min(190, (bounds.width - 32) / CGFloat(n))
        marcos = (0..<n).map { NSRect(x: CGFloat($0) * w, y: 1, width: w - 4, height: bounds.height - 2) }
        mas = NSRect(x: CGFloat(n) * w + 2, y: 2, width: 24, height: 24)
    }
    private func cruz(_ m: NSRect) -> NSRect { NSRect(x: m.maxX - 22, y: m.midY - 8, width: 16, height: 16) }
    override func draw(_ r: NSRect) {
        guard let p = panel else { return }
        calcular()
        for (i, m) in marcos.enumerated() {
            let sel = i == p.indice
            if sel {
                Tema.relleno.setFill(); NSBezierPath(roundedRect: m, xRadius: 13, yRadius: 13).fill()
                Tarjeta.borde(m.insetBy(dx: 0.5, dy: 0.5), 12.5)
            } else if let q = raton, m.contains(q) { Tema.encima.setFill(); NSBezierPath(roundedRect: m, xRadius: 13, yRadius: 13).fill() }
            let est = NSMutableParagraphStyle(); est.lineBreakMode = .byTruncatingTail; est.alignment = .center
            let a: [NSAttributedString.Key: Any] = [.font: Tema.redonda(12, sel ? .semibold : .medium), .foregroundColor: sel ? Tema.texto : Tema.secundario, .paragraphStyle: est]
            (p.pestanas[i].titulo as NSString).draw(in: NSRect(x: m.minX + 22, y: m.midY - 8, width: m.width - 44, height: 17), withAttributes: a)
            if p.pestanas.count > 1, sel || (raton.map(m.contains) ?? false) { simbolo("xmark", cruz(m), 8.5) }
        }
        simbolo("plus", mas, 11)
    }
    private func simbolo(_ s: String, _ m: NSRect, _ t: CGFloat) {
        guard let i = NSImage(systemSymbolName: s, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: t, weight: .bold).applying(.init(paletteColors: [Tema.secundario]))) else { return }
        i.draw(in: NSRect(x: m.midX - i.size.width / 2, y: m.midY - i.size.height / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    override func mouseMoved(with e: NSEvent) { raton = convert(e.locationInWindow, from: nil); needsDisplay = true }
    override func mouseExited(with e: NSEvent) { raton = nil; needsDisplay = true }
    override func mouseDown(with e: NSEvent) {
        guard let p = panel else { return }
        p.activar()
        let q = convert(e.locationInWindow, from: nil)
        if mas.contains(q) { p.nuevaPestana(); return }
        guard let i = marcos.firstIndex(where: { $0.contains(q) }) else { return }
        if p.pestanas.count > 1, cruz(marcos[i]).contains(q) { p.cerrarPestana(i) } else if i != p.indice { p.elegir(i) }
        p.enfocar()
    }
    override func accessibilityChildren() -> [Any]? {
        guard let p = panel, let w = window else { return nil }
        calcular()
        return p.pestanas.enumerated().map { i, t in
            NSAccessibilityElement.element(withRole: .radioButton, frame: w.convertToScreen(convert(marcos[i], to: nil)), label: t.titulo, parent: self)
        }
    }
}

/// Ruta de la carpeta: cada tramo se puede pulsar.
final class BarraRuta: NSView {
    weak var panel: Panel?
    private var tramos: [(URL?, String, NSRect)] = []
    private var raton: NSPoint?
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        setAccessibilityRole(.group); setAccessibilityLabel("Ruta")
    }
    required init?(coder: NSCoder) { fatalError() }
    func refrescar() { needsDisplay = true }
    private var cadena: [URL] {
        guard let p = panel else { return [] }
        var r: [URL] = [], u = p.pestana.url.standardizedFileURL
        let tope = Entorno.inicio.path
        while true {
            r.insert(u, at: 0)
            if u.path == "/" || u.path == tope { return r }
            u = u.deletingLastPathComponent()
        }
    }
    private let fuente = Tema.redonda(12, .medium)
    private func calcular() {
        tramos = []
        guard let p = panel else { return }
        if let e = p.pestana.etiqueta { tramos = [(nil, "Elementos con la etiqueta \(e)", NSRect(x: 0, y: 2, width: bounds.width, height: 24))]; return }
        var partes = cadena.map { ($0 as URL?, $0.path == Entorno.inicio.path && !Entorno.pruebas ? "Inicio" : nombreCarpeta($0)) }
        func ancho(_ s: String) -> CGFloat { min(200, ceil((s as NSString).size(withAttributes: [.font: fuente]).width) + 16) }
        func suma() -> CGFloat { partes.reduce(0) { $0 + ancho($1.1) + 12 } }
        var recortada = false
        while partes.count > (recortada ? 2 : 1), suma() > bounds.width {
            let u = partes[0].0
            partes.removeFirst(recortada ? 2 : 1)
            partes.insert((recortada ? partes.first?.0?.deletingLastPathComponent() ?? u : u, "…"), at: 0)
            recortada = true
        }
        var x: CGFloat = 0
        for (u, n) in partes { let w = min(ancho(n), bounds.width - x); tramos.append((u, n, NSRect(x: x, y: 2, width: w, height: 24))); x += w + 12 }
    }
    override func draw(_ r: NSRect) {
        calcular()
        let est = NSMutableParagraphStyle(); est.lineBreakMode = .byTruncatingMiddle
        for (i, (_, n, m)) in tramos.enumerated() {
            let ultimo = i == tramos.count - 1
            if let q = raton, m.contains(q) { Tema.encima.setFill(); NSBezierPath(roundedRect: m, xRadius: 12, yRadius: 12).fill() }
            (n as NSString).draw(in: NSRect(x: m.minX + 8, y: m.midY - 8, width: m.width - 12, height: 17), withAttributes: [.font: fuente, .foregroundColor: ultimo ? Tema.texto : Tema.secundario, .paragraphStyle: est])
            if !ultimo, let s = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 8, weight: .bold).applying(.init(paletteColors: [Tema.secundario]))) {
                s.draw(in: NSRect(x: m.maxX + 6 - s.size.width / 2, y: m.midY - s.size.height / 2, width: s.size.width, height: s.size.height), from: .zero, operation: .sourceOver, fraction: 0.7, respectFlipped: true, hints: nil)
            }
        }
    }
    override func mouseMoved(with e: NSEvent) { raton = convert(e.locationInWindow, from: nil); needsDisplay = true }
    override func mouseExited(with e: NSEvent) { raton = nil; needsDisplay = true }
    override func mouseDown(with e: NSEvent) {
        panel?.activar()
        let q = convert(e.locationInWindow, from: nil)
        if let t = tramos.first(where: { $0.2.contains(q) }), let u = t.0 { panel?.ir(u) }
        panel?.enfocar()
    }
    override func accessibilityChildren() -> [Any]? {
        guard let w = window else { return nil }
        return tramos.map { NSAccessibilityElement.element(withRole: .button, frame: w.convertToScreen(convert($0.2, to: nil)), label: $0.1, parent: self) }
    }
}

/// Búsqueda con Spotlight. Se detiene al reunir los resultados: no queda nada activo en reposo.
final class Buscador: NSObject {
    private var q: NSMetadataQuery?
    private var espera: DispatchWorkItem?
    var alTerminar: (([URL]) -> Void)?
    static let limite = 500

    func buscar(texto: String, etiqueta: String?) {
        parar()
        let w = DispatchWorkItem { [weak self] in self?.lanzar(texto, etiqueta) }
        espera = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }
    private func lanzar(_ texto: String, _ etiqueta: String?) {
        let c = NSMetadataQuery()
        if let etiqueta { c.predicate = NSPredicate(format: "kMDItemUserTags == %@", etiqueta) } else {
            let partes = texto.split(separator: " ").map { p -> NSPredicate in
                var s = String(p)
                for x in ["\\", "*", "?"] { s = s.replacingOccurrences(of: x, with: "\\" + x) }
                return NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*\(s)*")
            }
            guard !partes.isEmpty else { alTerminar?([]); return }
            c.predicate = partes.count == 1 ? partes[0] : NSCompoundPredicate(andPredicateWithSubpredicates: partes)
        }
        c.searchScopes = Entorno.raiz.map { [$0] } ?? [NSMetadataQueryLocalComputerScope]
        NotificationCenter.default.addObserver(self, selector: #selector(listo), name: .NSMetadataQueryDidFinishGathering, object: c)
        q = c
        if !c.start() { parar(); alTerminar?([]) }
    }
    @objc private func listo(_ n: Notification) {
        guard let c = n.object as? NSMetadataQuery, c === q else { return }
        c.disableUpdates()
        let r = (0..<min(c.resultCount, Self.limite)).compactMap { ((c.result(at: $0) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemPathKey) as? String).map { URL(fileURLWithPath: $0) } }
        parar()
        alTerminar?(r.filter { Entorno.permitida($0) })
    }
    func parar() {
        espera?.cancel(); espera = nil
        if let c = q { NotificationCenter.default.removeObserver(self, name: .NSMetadataQueryDidFinishGathering, object: c); c.stop(); q = nil }
    }
}

extension NSAccessibilityElement {
    static func element(withRole r: NSAccessibility.Role, frame: NSRect, label: String, parent: Any) -> NSAccessibilityElement {
        let e = NSAccessibilityElement()
        e.setAccessibilityRole(r); e.setAccessibilityFrame(frame); e.setAccessibilityLabel(label); e.setAccessibilityParent(parent)
        return e
    }
}
