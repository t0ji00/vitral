import AppKit
import Nucleo
import SwiftUI

enum TipoSeccion {
    case papelera, aplicaciones
    var titulo: String { self == .papelera ? "Papelera" : "Aplicaciones" }
    var simbolo: String { self == .papelera ? "trash.fill" : "square.grid.3x3.fill" }
}

final class TablaSeccion: NSTableView {
    weak var seccion: SeccionTabla?
    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty, e.keyCode == 49 { seccion?.ventana?.vistaRapida(nil); return }
        super.keyDown(with: e)
    }
    override func menu(for e: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        let f = row(at: convert(e.locationInWindow, from: nil))
        guard f >= 0 else { return nil }
        if !selectedRowIndexes.contains(f) { selectRowIndexes([f], byExtendingSelection: false) }
        return seccion?.menuFilas()
    }
}

/// Base de Papelera y Aplicaciones: botones, aviso, tabla ordenable y estado.
class SeccionTabla: NSView, NSTableViewDataSource, NSTableViewDelegate {
    let tipo: TipoSeccion
    weak var ventana: Ventana?
    let tabla = TablaSeccion()
    private(set) var texto = ""
    var orden: (id: String, asc: Bool)
    let botones = NSStackView(), franja = NSStackView(), estado = etiqueta("", Tema.redonda(11, .medium), Tema.secundario)
    private let vacio = etiqueta("", Tema.redonda(13, .medium), Tema.secundario)
    private let columnas: [(id: String, titulo: String, ancho: CGFloat, derecha: Bool)]

    init(_ t: TipoSeccion, _ v: Ventana, columnas: [(id: String, titulo: String, ancho: CGFloat, derecha: Bool)], orden: (id: String, asc: Bool)) {
        tipo = t; ventana = v; self.columnas = columnas; self.orden = orden
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let tarjeta = Tarjeta(); tarjeta.llenar(self)
        for c in columnas {
            let k = NSTableColumn(identifier: .init(c.id)), h = CabeceraCelda(textCell: c.titulo)
            h.alignment = c.derecha ? .right : .left
            k.headerCell = h; k.width = c.ancho; k.minWidth = min(c.ancho, 80)
            k.resizingMask = c.id == "nombre" ? [.autoresizingMask, .userResizingMask] : .userResizingMask
            tabla.addTableColumn(k)
        }
        // Aire a la derecha, para que las cifras no toquen el borde.
        let aire = NSTableColumn(identifier: .init("margen")); aire.headerCell = CabeceraCelda(textCell: ""); aire.width = 10; aire.minWidth = 10; aire.maxWidth = 10; aire.resizingMask = []; tabla.addTableColumn(aire)
        tabla.seccion = self
        tabla.headerView = Cabecera(frame: NSRect(x: 0, y: 0, width: 100, height: 26))
        tabla.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tabla.rowHeight = 30; tabla.intercellSpacing = .zero
        tabla.backgroundColor = .clear; tabla.style = .plain
        tabla.dataSource = self; tabla.delegate = self
        tabla.target = self; tabla.doubleAction = #selector(doble)
        tabla.setAccessibilityLabel(t.titulo)
        for x in [botones, franja] { x.orientation = .horizontal; x.spacing = 8; x.alignment = .centerY }
        franja.isHidden = true
        let s = desplazador(tabla); s.automaticallyAdjustsContentInsets = false
        let pila = NSStackView(views: [botones, franja, s, estado])
        pila.orientation = .vertical; pila.spacing = 8; pila.alignment = .leading; pila.distribution = .fill
        pila.llenar(tarjeta, NSEdgeInsets(top: 12, left: 0, bottom: 8, right: 0))
        s.setContentHuggingPriority(.init(1), for: .vertical)
        for (x, m) in [(botones, 14), (franja, 14), (s, 2), (estado, 16)] as [(NSView, CGFloat)] {
            x.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([x.leadingAnchor.constraint(equalTo: tarjeta.leadingAnchor, constant: m), x.trailingAnchor.constraint(equalTo: tarjeta.trailingAnchor, constant: -m)])
        }
        vacio.alignment = .center; vacio.maximumNumberOfLines = 4; vacio.cell?.usesSingleLineMode = false; vacio.lineBreakMode = .byWordWrapping
        tarjeta.addSubview(vacio)
        NSLayoutConstraint.activate([vacio.centerXAnchor.constraint(equalTo: s.centerXAnchor), vacio.centerYAnchor.constraint(equalTo: s.centerYAnchor), vacio.widthAnchor.constraint(lessThanOrEqualTo: s.widthAnchor, constant: -60)])
        marcarOrden()
    }
    required init?(coder: NSCoder) { fatalError() }

    func ponerFranja(_ t: String, _ b: [(String, () -> Void)]) {
        franja.arrangedSubviews.forEach { $0.removeFromSuperview() }
        franja.isHidden = t.isEmpty
        guard !t.isEmpty else { return }
        let l = NSTextField(wrappingLabelWithString: t)
        l.font = Tema.redonda(12); l.textColor = Tema.texto; l.isSelectable = false
        l.setContentHuggingPriority(.init(1), for: .horizontal); l.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        franja.addArrangedSubview(l)
        for (n, f) in b { franja.addArrangedSubview(BotonTexto(n, activo: true, f)) }
    }
    func avisar(_ s: String?) { vacio.stringValue = s ?? ""; vacio.isHidden = s == nil }
    private func marcarOrden() {
        for c in tabla.tableColumns { (c.headerCell as? CabeceraCelda)?.sentido = c.identifier.rawValue == orden.id ? orden.asc : nil }
        tabla.headerView?.needsDisplay = true
    }
    func tableView(_ t: NSTableView, didClick c: NSTableColumn) {
        let id = c.identifier.rawValue
        guard id != "margen" else { return }
        orden = (id, orden.id == id ? !orden.asc : id == "nombre" || id == "origen")
        marcarOrden(); rehacer()
    }
    func tableView(_ t: NSTableView, rowViewForRow r: Int) -> NSTableRowView? { let f = FilaPildora(); return f }
    func buscar(_ s: String) { texto = s; rehacer() }
    func enfocar() { window?.makeFirstResponder(tabla) }
    func tableViewSelectionDidChange(_ n: Notification) { cambioSeleccion(); ventana?.seccionCambio() }
    func celda(_ id: String) -> NSView {
        let k = NSUserInterfaceItemIdentifier("s-" + id)
        if let v = tabla.makeView(withIdentifier: k, owner: nil) { return v }
        let v: NSView = id == "nombre" ? CeldaNombre(flecha: false) : CeldaTexto(derecha: columnas.first { $0.id == id }?.derecha ?? false)
        v.identifier = k
        return v
    }
    static func coincide(_ n: String, _ t: String) -> Bool { t.split(separator: " ").allSatisfy { n.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }

    // A cargo de cada sección.
    func recargar() {}
    func rehacer() {}
    func parar() {}
    func cambioSeleccion() {}
    func menuFilas() -> NSMenu? { nil }
    @objc func doble() {}
    var paraVer: [Elemento] { [] }
    /// Comprueba que se pueda enseñar lo elegido; si no, explica por qué.
    func puedeVer() -> Bool { true }
    func numberOfRows(in t: NSTableView) -> Int { 0 }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? { nil }
}

// MARK: Acceso a la Papelera

/// macOS protege la Papelera. Lo enviado desde aquí siempre se puede usar; para ver el resto basta con que lo cuente Finder,
/// que es menos que el Acceso total al disco. Si la persona ya dio ese acceso, se lee directamente.
enum AccesoPapelera {
    enum Estado: Equatable { case completo, finder, porPedir, negado, sinFinder }
    static var simulado: Estado?

    static func estado(preguntar: Bool = false) -> Estado {
        if let s = simulado { return s }
        if Entorno.pruebas { return .completo }
        if let d = opendir(Entorno.zonasPapelera()[0].path) { closedir(d); return .completo }
        guard var t = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder").aeDesc?.pointee else { return .sinFinder }
        switch Int(AEDeterminePermissionToAutomateTarget(&t, typeWildCard, typeWildCard, preguntar)) {
        case 0: return .finder
        case -1744: return .porPedir
        case Int(procNotFound): return .sinFinder
        default: return .negado
        }
    }
    static func fuente(_ e: Estado? = nil) -> FuentePapelera {
        switch e ?? estado() {
        case .completo: return FuenteDirecta(zonas: Entorno.zonasPapelera, registro: Entorno.registro, cajas: Entorno.pruebas)
        case .finder: return FuenteFinder(registro: Entorno.registro, paso: Entorno.datos)
        default: return FuentePropia(Entorno.registro)
        }
    }
    static func restaurar(_ l: [(EnPapelera, URL)], _ f: FuentePapelera, _ t: Trabajo, _ res: @escaping Motor.Resolver) -> Resultado {
        var r = Resultado()
        for (x, d) in l {
            if t.cancelado { r.cancelado = true; break }
            let y = Entorno.motor.restaurar(x, de: f, a: d, registro: Entorno.registro, trabajo: t, resolver: res)
            r.pasos += y.pasos; r.fallos += y.fallos; r.finales += y.finales; r.omitidos += y.omitidos
            if y.cancelado { r.cancelado = true; break }
        }
        return r
    }
    /// Lo que se quedara a medio camino por un cierre inesperado vuelve a la Papelera.
    static func recogerPaso() {
        guard !Entorno.pruebas, Operaciones.yo.cursos.isEmpty else { return }
        let d = Entorno.datos
        for c in (try? Disco.hijos(d)) ?? [] where c.hasPrefix(Disco.prefijoPaso) {
            for x in (try? Disco.hijos(d.hijo(c))) ?? [] where x != ".DS_Store" { _ = try? Entorno.motor.papelera.enviar(d.hijo(c).hijo(x)) }
            rmdir(d.hijo(c).path)
        }
    }
}

final class SeccionPapelera: SeccionTabla {
    private struct Fila { var x: EnPapelera; let e: Elemento }
    private var todas: [Fila] = [], filas: [Fila] = []
    private(set) var acceso = AccesoPapelera.Estado.porPedir
    private var gen = 0, vaciarLuego = false, cargada = false
    private var bRestaurar: BotonTexto!, bEliminar: BotonTexto!, bVaciar: BotonTexto!
    /// Para las pruebas: qué carpeta «elige» la persona.
    var elegir: ((String, @escaping (URL?) -> Void) -> Void)?

    init(_ v: Ventana) {
        super.init(.papelera, v, columnas: [("nombre", "Nombre", 280, false), ("origen", "Estaba en", 220, false), ("fecha", "Modificado", 142, false), ("tamano", "Tamaño", 90, true)], orden: ("nombre", true))
        tabla.allowsMultipleSelection = true
        tabla.setDraggingSourceOperationMask([.copy, .move, .generic], forLocal: false)
        tabla.setDraggingSourceOperationMask([.copy, .move, .generic], forLocal: true)
        tabla.registerForDraggedTypes([.fileURL])
        bRestaurar = BotonTexto("Restaurar", activo: false) { [weak self] in self?.restaurar() }
        bEliminar = BotonTexto("Eliminar definitivamente…", activo: false) { [weak self] in self?.eliminarElegidos() }
        bVaciar = BotonTexto("Vaciar Papelera…", activo: false) { [weak self] in self?.vaciar() }
        let m = NSView(); m.setContentHuggingPriority(.init(1), for: .horizontal)
        for x in [bRestaurar, bEliminar, m, bVaciar] as [NSView] { botones.addArrangedSubview(x) }
        cambioSeleccion()
    }
    required init?(coder: NSCoder) { fatalError() }

    var nombres: [String] { filas.map(\.x.nombre) }
    private var elegidas: [EnPapelera] { tabla.selectedRowIndexes.compactMap { filas.indices.contains($0) ? filas[$0].x : nil } }
    override var paraVer: [Elemento] { tabla.selectedRowIndexes.compactMap { filas.indices.contains($0) ? filas[$0].e : nil } }
    func seleccionar(_ n: [String]) { tabla.selectRowIndexes(IndexSet(filas.indices.filter { n.contains(filas[$0].x.nombre) }), byExtendingSelection: false) }

    override func recargar() { cargar(preguntar: false) }
    private func cargar(preguntar: Bool) {
        gen += 1
        let g = gen
        if !cargada { avisar("Leyendo la Papelera…") }
        DispatchQueue.global(qos: .userInitiated).async {
            DispatchQueue.main.sync { AccesoPapelera.recogerPaso() }
            let a = AccesoPapelera.estado(preguntar: preguntar)
            let r = Result { try AccesoPapelera.fuente(a).listar().map { Fila(x: $0, e: Elemento(url: $0.url)) } }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.gen == g else { return }
                self.acceso = a; self.cargada = true
                self.franjaDeAcceso()
                switch r {
                case .success(let l): self.todas = l; self.rehacer(); self.pesar(g)
                case .failure(let e): self.todas = []; self.rehacer(); self.avisar((e as? ErrorArchivos)?.texto ?? "No se pudo leer la Papelera.")
                }
                if self.vaciarLuego { self.vaciarLuego = false; self.vaciar() }
            }
        }
    }
    private func franjaDeAcceso() {
        switch acceso {
        case .completo, .finder: ponerFranja("", [])
        case .porPedir:
            ponerFranja("Aquí está lo que enviaste a la Papelera desde \(Entorno.nombre). Para ver también el resto, macOS te preguntará si \(Entorno.nombre) puede controlar Finder. Solo se usa para ver, sacar y vaciar lo que hay en la Papelera.", [("Ver toda la Papelera", { [weak self] in self?.cargar(preguntar: true) })])
        case .negado:
            ponerFranja("Aquí está lo que enviaste a la Papelera desde \(Entorno.nombre). Para ver el resto, activa Finder dentro de \(Entorno.nombre) en Ajustes del Sistema › Privacidad y seguridad › Automatización.", [
                ("Abrir Ajustes", { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) }), ("Reintentar", { [weak self] in self?.recargar() })])
        case .sinFinder: ponerFranja("Finder no está abierto. Ábrelo para ver toda la Papelera.", [("Reintentar", { [weak self] in self?.recargar() })])
        }
    }
    var limitada: Bool { ![.completo, .finder].contains(acceso) }
    /// Las carpetas se pesan después, para no retrasar la lista.
    private func pesar(_ g: Int) {
        let l = todas.filter { $0.x.tamano == nil }.map(\.x.url)
        guard !l.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            for u in l {
                // Lo que solo ve Finder no se puede recorrer: su tamaño queda sin saberse, no a cero.
                guard let d = opendir(u.path) else { continue }
                closedir(d)
                let b = Listado.tamanoTotal(u, seguir: { self?.gen == g }).bytes
                DispatchQueue.main.async {
                    guard let self, self.gen == g else { return }
                    if let i = self.todas.firstIndex(where: { $0.x.url == u }) { self.todas[i].x.tamano = b }
                    if let i = self.filas.firstIndex(where: { $0.x.url == u }) { self.filas[i].x.tamano = b; self.tabla.reloadData(forRowIndexes: [i], columnIndexes: IndexSet(0..<self.tabla.numberOfColumns)); self.cambioSeleccion() }
                }
            }
        }
    }
    override func parar() { gen += 1 }
    override func rehacer() {
        let marcadas = Set(elegidas.map(\.url))
        filas = (texto.isEmpty ? todas : todas.filter { Self.coincide($0.x.nombre, texto) }).sorted { a, b in
            let n = a.x.nombre.localizedStandardCompare(b.x.nombre)
            let r: ComparisonResult
            switch orden.id {
            case "fecha": r = a.x.fecha.compare(b.x.fecha)
            case "tamano": r = (a.x.tamano ?? -1) == (b.x.tamano ?? -1) ? .orderedSame : (a.x.tamano ?? -1) < (b.x.tamano ?? -1) ? .orderedAscending : .orderedDescending
            case "origen": r = (a.x.origen?.path ?? "").localizedStandardCompare(b.x.origen?.path ?? "")
            default: r = n
            }
            if r == .orderedSame { return n == .orderedSame ? a.x.url.path < b.x.url.path : n == .orderedAscending }
            return (r == .orderedAscending) == orden.asc
        }
        tabla.reloadData()
        tabla.selectRowIndexes(IndexSet(filas.indices.filter { marcadas.contains(filas[$0].x.url) }), byExtendingSelection: false)
        avisar(!filas.isEmpty ? nil : !texto.isEmpty ? "Nada coincide con «\(texto)»" : limitada ? "Todavía no has enviado nada a la Papelera desde \(Entorno.nombre)." : "La Papelera está vacía")
        cambioSeleccion()
    }
    override func cambioSeleccion() {
        guard bVaciar != nil else { return }
        let s = elegidas
        bRestaurar.isEnabled = !s.isEmpty; bEliminar.isEnabled = !s.isEmpty
        bVaciar.isEnabled = !limitada && !todas.isEmpty
        bVaciar.toolTip = limitada ? "Hace falta ver toda la Papelera para poder vaciarla." : nil
        estado.stringValue = s.isEmpty ? Self.resumen(filas.map(\.x)) : "\(Formato.plural(s.count, "seleccionado", "seleccionados")) · \(Self.peso(s))"
    }
    static func peso(_ l: [EnPapelera]) -> String {
        let b = Formato.bytes(l.reduce(0) { $0 + ($1.tamano ?? 0) }), n = l.filter { $0.tamano == nil }.count
        return n == 0 ? b : n == l.count ? "tamaño sin calcular" : "al menos \(b)"
    }
    static func resumen(_ l: [EnPapelera]) -> String { l.isEmpty ? "Sin elementos" : "\(Formato.plural(l.count, "elemento", "elementos")) · \(peso(l))" }

    // MARK: Tabla
    override func numberOfRows(in t: NSTableView) -> Int { filas.count }
    override func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        guard let id = c?.identifier.rawValue, id != "margen", filas.indices.contains(row) else { return nil }
        let v = celda(id), f = filas[row]
        if let n = v as? CeldaNombre { n.poner(f.e, conFlecha: false); return n }
        let s = (v as! CeldaTexto).texto
        switch id {
        case "origen": s.stringValue = f.x.origen.map { Formato.ruta($0.deletingLastPathComponent()) } ?? "No se sabe"; s.toolTip = f.x.origen?.path
        case "fecha": s.stringValue = Formato.fecha(f.x.fecha)
        default: s.stringValue = f.x.tamano.map(Formato.bytes) ?? "—"
        }
        return v
    }
    func tableView(_ t: NSTableView, pasteboardWriterForRow r: Int) -> NSPasteboardWriting? { filas[r].x.url as NSURL }
    func tableView(_ t: NSTableView, validateDrop i: NSDraggingInfo, proposedRow r: Int, proposedDropOperation o: NSTableView.DropOperation) -> NSDragOperation {
        guard !Ventana.paraPapelera(i).isEmpty else { return [] }
        t.setDropRow(-1, dropOperation: .on)
        return i.draggingSourceOperationMask.contains(.move) ? .move : .generic
    }
    func tableView(_ t: NSTableView, acceptDrop i: NSDraggingInfo, row r: Int, dropOperation o: NSTableView.DropOperation) -> Bool { ventana?.enviarAPapelera(Ventana.paraPapelera(i)); return true }
    override func menuFilas() -> NSMenu? {
        let m = NSMenu()
        m.addItem(MenuCierre("Restaurar") { [weak self] in self?.restaurar() })
        m.addItem(MenuCierre("Restaurar en…") { [weak self] in self?.restaurar(preguntando: true) })
        m.addItem(MenuCierre("Vista Rápida") { [weak self] in self?.ventana?.vistaRapida(nil) })
        m.addItem(.separator())
        m.addItem(MenuCierre("Eliminar definitivamente…") { [weak self] in self?.eliminarElegidos() })
        return m
    }
    override func doble() { if tabla.clickedRow >= 0 { ventana?.vistaRapida(nil) } }
    override func puedeVer() -> Bool {
        guard let u = elegidas.first?.url else { return true }
        let f = open(u.path, O_RDONLY | O_NONBLOCK)
        if f >= 0 { close(f); return true }
        guard errno == EPERM || errno == EACCES else { return true }
        ventana?.avisar("macOS no deja ver este elemento desde aquí", "Lo envió a la Papelera otra app. Restáuralo para poder abrirlo.")
        return false
    }

    // MARK: Restaurar
    func restaurar(preguntando: Bool = false) {
        let l = elegidas
        guard !l.isEmpty, let v = ventana else { return }
        var sd: ObjCBool = false
        let saben = preguntando ? [] : l.filter { $0.origen.map { FileManager.default.fileExists(atPath: $0.deletingLastPathComponent().path, isDirectory: &sd) && sd.boolValue } ?? false }
        let perdidos = l.filter { x in !saben.contains(x) }
        let seguir = { [weak self] (d: URL?) in
            let plan = saben.map { ($0, $0.origen!) } + (d.map { d in perdidos.map { ($0, d.hijo($0.origen?.lastPathComponent ?? $0.nombre)) } } ?? [])
            guard !plan.isEmpty, let self else { return }
            let r = v.resolutor(true, plan.count > 1), a = self.acceso
            Operaciones.yo.lanzar("Restaurando \(Formato.plural(plan.count, "elemento", "elementos"))", { AccesoPapelera.restaurar(plan, AccesoPapelera.fuente(a), $0, r) }) { x in
                v.terminar("restaurar", x)
                guard let f = x.finales.first else { return }
                let en = Set(x.finales.map { $0.deletingLastPathComponent().path })
                Operaciones.yo.avisar(x.finales.count == 1 ? "«\(f.lastPathComponent)» restaurado" : "\(x.finales.count) elementos restaurados", en.count == 1 ? "Está en \(Formato.ruta(f.deletingLastPathComponent()))." : "Cada uno está donde estaba.")
            }
        }
        guard !perdidos.isEmpty else { seguir(nil); return }
        let q = preguntando ? "Elige dónde restaurar \(perdidos.count == 1 ? "«\(perdidos[0].nombre)»" : "\(perdidos.count) elementos")."
            : perdidos.count == 1 ? (perdidos[0].origen == nil ? "No se sabe dónde estaba «\(perdidos[0].nombre)»." : "La carpeta donde estaba «\(perdidos[0].nombre)» ya no existe.") + " Elige dónde dejarlo."
            : "De \(perdidos.count) elementos no se sabe dónde estaban, o su carpeta ya no existe. Elige dónde dejarlos."
        if let elegir { elegir(q, seguir); return }
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.message = q; p.prompt = "Restaurar aquí"
        p.beginSheetModal(for: v.window!) { seguir($0 == .OK ? p.url : nil) }
    }

    // MARK: Eliminar
    func eliminarElegidos() { confirmar(elegidas, vaciar: false) }
    func vaciar() { guard !limitada else { return }; confirmar(todas.map(\.x), vaciar: true) }
    func vaciarCuandoCargue() { if cargada { vaciar() } else { vaciarLuego = true } }
    /// Única puerta al borrado permanente. Se borra exactamente la lista confirmada, no lo que llegue después.
    private func confirmar(_ l: [EnPapelera], vaciar: Bool) {
        guard !l.isEmpty, let v = ventana else { return }
        let sin = l.filter { $0.tamano == nil }.count
        v.presentar(HojaConfirmar(titulo: vaciar ? "¿Vaciar la Papelera?" : l.count == 1 ? "¿Eliminar «\(l[0].nombre)» para siempre?" : "¿Eliminar \(l.count) elementos para siempre?",
                                  cifra: "\(Formato.plural(l.count, "elemento", "elementos")) · \(Self.peso(l))",
                                  nota: sin == 0 ? nil : "No se conoce el tamaño de \(Formato.plural(sin, "carpeta", "carpetas")).",
                                  boton: vaciar ? "Vaciar Papelera" : "Eliminar para siempre", hacer: { [weak self] in v.cerrarModal(); self?.eliminar(l, bloqueados: false) }, cancelar: { v.cerrarModal() }))
    }
    /// Lo mismo que pulsar el botón de la hoja; solo existe con datos de prueba.
    func confirmarParaPruebas(_ n: [String]?) { guard Entorno.pruebas else { return }; eliminar(todas.map(\.x).filter { n?.contains($0.nombre) ?? true }, bloqueados: false) }
    private func eliminar(_ l: [EnPapelera], bloqueados: Bool) {
        let a = acceso
        Operaciones.yo.lanzar("Eliminando \(Formato.plural(l.count, "elemento", "elementos"))", { Entorno.motor.eliminar(l, de: AccesoPapelera.fuente(a), registro: Entorno.registro, bloqueados: bloqueados, trabajo: $0) }) { [weak self] r in
            self?.recargar()
            let cerrados = Set(r.fallos.filter { $0.error.codigo == Motor.codigoBloqueado }.map(\.url)), otros = r.fallos.filter { $0.error.codigo != Motor.codigoBloqueado }
            guard let v = self?.ventana else { return }
            if !otros.isEmpty { v.informar(otros); return }
            let b = l.filter { cerrados.contains($0.url) }
            guard !b.isEmpty, !bloqueados else { return }
            v.presentar(HojaConfirmar(titulo: b.count == 1 ? "«\(b[0].nombre)» está bloqueado" : "\(b.count) elementos están bloqueados", cifra: "\(Formato.plural(b.count, "elemento", "elementos")) · \(Self.peso(b))", nota: "Alguien los protegió para que no se borraran por error.",
                                      boton: "Eliminar de todos modos", hacer: { v.cerrarModal(); self?.eliminar(b, bloqueados: true) }, cancelar: { v.cerrarModal() }))
        }
    }
}

/// Confirmación del borrado permanente. Intro y Esc cancelan; eliminar exige pulsar su botón.
struct HojaConfirmar: View {
    let titulo: String, cifra: String, nota: String?, boton: String
    let hacer: () -> Void, cancelar: () -> Void
    private let rojo = Color(nsColor: NSColor(hex: 0xC93A2E)), letra = Color(nsColor: .par(NSColor(hex: 0xB42A1F), NSColor(hex: 0xFF8A7E)))
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "trash.fill").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white).frame(width: 60, height: 60).background(Circle().fill(rojo))
            Text(titulo).font(.system(size: 18, weight: .bold, design: .rounded)).foregroundStyle(Color.tinta).multilineTextAlignment(.center).lineLimit(3).truncationMode(.middle)
            Text(cifra).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Color.tinta)
            Text("Esto no se puede deshacer: ⌘Z no los recupera.\(nota.map { "\n" + $0 } ?? "")").font(.system(size: 12.5)).foregroundStyle(Color.suave).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button(action: hacer) {
                    Text(boton).font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(letra).padding(.horizontal, 15).frame(height: 30)
                        .background(Capsule().fill(Color(nsColor: Tema.relleno))).overlay(Capsule().strokeBorder(letra.opacity(0.6), lineWidth: 1)).contentShape(Capsule())
                }.buttonStyle(.plain)
                BotonPildora(titulo: "Cancelar", principal: true, accion: cancelar).keyboardShortcut(.defaultAction)
            }.padding(.top, 4)
        }.padding(26).frame(width: 400)
    }
}
