import AppKit
import Nucleo

/// Barra lateral: favoritos (se reordenan arrastrando), discos y etiquetas.
final class Lateral: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private enum Fila { case titulo(String, String), favorito(URL), disco(Entorno.DiscoVisible), etiqueta(String, NSColor), seccion(TipoSeccion) }
    private static let tipoFila = NSPasteboard.PasteboardType("es.miarchivos.favorito")
    private var filas: [Fila] = []
    let tabla = Tabla2()
    private weak var ventana: Ventana?
    private var callada = false

    final class Tabla2: NSTableView {
        var alMenu: ((Int) -> NSMenu?)?
        override func menu(for e: NSEvent) -> NSMenu? { alMenu?(row(at: convert(e.locationInWindow, from: nil))) }
        override var acceptsFirstResponder: Bool { false }
    }

    init(_ v: Ventana) {
        ventana = v
        super.init(frame: .zero)
        let c = NSTableColumn(identifier: .init("x")); c.resizingMask = .autoresizingMask
        tabla.addTableColumn(c); tabla.headerView = nil
        tabla.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tabla.backgroundColor = .clear; tabla.style = .plain; tabla.intercellSpacing = NSSize(width: 0, height: 1)
        tabla.dataSource = self; tabla.delegate = self
        tabla.target = self; tabla.action = #selector(pulsar)
        tabla.registerForDraggedTypes([.fileURL, Self.tipoFila])
        tabla.alMenu = { [weak self] in self?.menu($0) }
        tabla.setAccessibilityLabel("Barra lateral")
        desplazador(tabla).llenar(self)
        let n = NotificationCenter.default
        n.addObserver(self, selector: #selector(rehacer), name: .favoritosCambiados, object: nil)
        n.addObserver(self, selector: #selector(ajuste), name: .ajustesCambiados, object: nil)
        for x in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(rehacer), name: x, object: nil)
        }
        rehacer()
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func ajuste(_ n: Notification) { if let k = n.object as? String, k.hasPrefix("ver") || k == "acento" { rehacer() } }
    @objc func rehacer() {
        let a = Ajustes.yo
        filas = []
        if a.verFavoritos { filas.append(.titulo("Favoritos", "verFavoritos")); filas += a.favoritos.map { .favorito($0) } }
        if a.verDiscos { filas.append(.titulo("Discos", "verDiscos")); filas += Entorno.discos().map { .disco($0) } }
        filas.append(.titulo("Utilidades", "")); filas += [.seccion(.aplicaciones), .seccion(.papelera)]
        if a.verEtiquetas { filas.append(.titulo("Etiquetas", "verEtiquetas")); filas += Entorno.etiquetas.map { .etiqueta($0.0, $0.1) } }
        callada = true; tabla.reloadData(); callada = false
        marcar()
    }
    /// Resalta la fila que corresponde al panel activo.
    func marcar() {
        guard let p = ventana?.activo.pestana else { return }
        let sec = ventana?.seccion?.tipo
        let i = filas.firstIndex {
            if case .seccion(let t) = $0 { return t == sec }
            if sec != nil { return false }
            switch $0 {
            case .favorito(let u): return p.etiqueta == nil && u.path == p.url.path
            case .disco(let d): return p.etiqueta == nil && d.url.path == p.url.path
            case .etiqueta(let n, _): return n == p.etiqueta
            default: return false
            }
        }
        callada = true
        tabla.selectRowIndexes(i.map { [$0] } ?? [], byExtendingSelection: false)
        callada = false
    }
    @objc private func pulsar() {
        guard tabla.clickedRow >= 0, let p = ventana?.activo else { return }
        if case .seccion(let t) = filas[tabla.clickedRow] { ventana?.abrirSeccion(t); return }
        if case .titulo = filas[tabla.clickedRow] { return }
        ventana?.cerrarSeccion()
        switch filas[tabla.clickedRow] {
        case .favorito(let u): NSEvent.modifierFlags.contains(.command) ? p.nuevaPestana(u) : p.ir(u)
        case .disco(let d): p.ir(d.url)
        case .etiqueta(let n, _): p.verEtiqueta(n)
        case .titulo, .seccion: break
        }
        p.enfocar()
        marcar()
    }
    private func menu(_ f: Int) -> NSMenu? {
        guard f >= 0 else { return nil }
        let m = NSMenu()
        func item(_ t: String, _ a: @escaping () -> Void) { m.addItem(MenuCierre(t, a)) }
        switch filas[f] {
        case .favorito(let u):
            item("Abrir en pestaña nueva") { [weak self] in self?.ventana?.activo.nuevaPestana(u) }
            m.addItem(.separator())
            item("Quitar de la barra lateral") { Ajustes.yo.favoritos.removeAll { $0.path == u.path } }
        case .disco(let d):
            item("Abrir en pestaña nueva") { [weak self] in self?.ventana?.activo.nuevaPestana(d.url) }
            if d.expulsable { item("Expulsar «\(d.nombre)»") { [weak self] in self?.ventana?.expulsar(d.url) } }
        case .seccion(let t):
            item("Abrir") { [weak self] in self?.ventana?.abrirSeccion(t) }
            if t == .papelera { m.addItem(.separator()); item("Vaciar Papelera…") { [weak self] in self?.ventana?.abrirSeccion(.papelera); (self?.ventana?.seccion as? SeccionPapelera)?.vaciarCuandoCargue() } }
        case .titulo(_, ""): return nil
        case .titulo(let t, let k): item("Ocultar «\(t)»") { Ajustes.yo.setValorVer(k, false) }
        case .etiqueta: return nil
        }
        return m
    }

    func numberOfRows(in t: NSTableView) -> Int { filas.count }
    func tableView(_ t: NSTableView, heightOfRow r: Int) -> CGFloat { if case .titulo = filas[r] { return r == 0 ? 24 : 34 }; if case .disco = filas[r] { return 40 }; return 30 }
    func tableView(_ t: NSTableView, shouldSelectRow r: Int) -> Bool { if case .titulo = filas[r] { return false }; return true }
    func tableView(_ t: NSTableView, rowViewForRow r: Int) -> NSTableRowView? { let f = FilaPildora(); f.sangria = 8; return f }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? { CeldaLateral(filas[row]) }

    private final class CeldaLateral: NSView, CeldaPintable {
        private let i = NSImageView(), n: NSTextField
        private var d: NSTextField?
        private var barra: BarraUso?
        private var esTitulo = false, color: NSColor?
        init(_ f: Fila) {
            n = etiqueta("", Tema.redonda(13, .medium))
            super.init(frame: .zero)
            var s = "folder.fill"
            switch f {
            case .titulo(let t, _):
                n.attributedStringValue = NSAttributedString(string: t.uppercased(), attributes: [.font: Tema.redonda(10, .bold), .kern: 0.6, .foregroundColor: Tema.secundario])
                esTitulo = true
                addSubview(n)
                NSLayoutConstraint.activate([n.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18), n.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5)])
                return
            case .favorito(let u): n.stringValue = nombreCarpeta(u); s = Self.simbolo(u); toolTip = Formato.ruta(u)
            case .disco(let x):
                n.stringValue = x.nombre; s = x.expulsable ? "externaldrive.fill" : "internaldrive.fill"
                if let l = x.libre, let t = x.total, t > 0 { barra = BarraUso(1 - Double(l) / Double(t)); barra!.toolTip = "\(Formato.bytes(l)) disponibles de \(Formato.bytes(t))" }
            case .seccion(let t): n.stringValue = t.titulo; s = t.simbolo
            case .etiqueta(let t, let c): n.stringValue = t; s = "circle.fill"; color = c
            }
            i.image = NSImage(systemSymbolName: s, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: color == nil ? 13 : 11, weight: .semibold))
            i.translatesAutoresizingMaskIntoConstraints = false
            addSubview(i); addSubview(n)
            NSLayoutConstraint.activate([i.centerXAnchor.constraint(equalTo: leadingAnchor, constant: 28), i.centerYAnchor.constraint(equalTo: n.centerYAnchor),
                                         n.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 44), n.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
                                         n.centerYAnchor.constraint(equalTo: centerYAnchor, constant: barra == nil ? 0 : -5)])
            if let b = barra {
                b.translatesAutoresizingMaskIntoConstraints = false; addSubview(b)
                NSLayoutConstraint.activate([b.leadingAnchor.constraint(equalTo: n.leadingAnchor), b.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -22), b.heightAnchor.constraint(equalToConstant: 4), b.topAnchor.constraint(equalTo: n.bottomAnchor, constant: 4)])
            }
            pintar(seleccionada: false, fuerte: true)
        }
        required init?(coder: NSCoder) { fatalError() }
        func pintar(seleccionada s: Bool, fuerte: Bool) {
            guard !esTitulo else { return }
            n.textColor = s ? Tema.sobreAcento : Tema.texto
            i.contentTintColor = color ?? (s ? Tema.sobreAcento : Tema.acento)
            barra?.sobre = s
        }
        static func simbolo(_ u: URL) -> String {
            switch u.lastPathComponent {
            case "Desktop", "Escritorio": return "menubar.dock.rectangle"
            case "Documents", "Documentos": return "doc.fill"
            case "Downloads", "Descargas": return "arrow.down.circle.fill"
            case "Pictures", "Fotos", "Imágenes": return "photo.fill"
            case "Music", "Música": return "music.note"
            case "Movies", "Películas": return "film.fill"
            case "Applications", "Aplicaciones": return "square.grid.3x3.fill"
            default: return u.path == Entorno.inicio.path ? "house.fill" : "folder.fill"
            }
        }
    }
    private final class BarraUso: NSView {
        let u: Double
        var sobre = false { didSet { needsDisplay = true } }
        init(_ u: Double) { self.u = min(1, max(0, u)); super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }
        override func draw(_ r: NSRect) {
            (sobre ? Tema.sobreAcento.withAlphaComponent(0.3) : Tema.relleno).setFill(); NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2).fill()
            (sobre ? Tema.sobreAcento : Tema.acento).setFill(); NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: bounds.width * u, height: bounds.height), xRadius: 2, yRadius: 2).fill()
        }
    }

    // MARK: Arrastre: reordenar, añadir carpetas y soltar archivos dentro
    private var primerFavorito: Int { 1 }
    func tableView(_ t: NSTableView, pasteboardWriterForRow r: Int) -> NSPasteboardWriting? {
        guard case .favorito = filas[r] else { return nil }
        let i = NSPasteboardItem(); i.setString(String(r), forType: Self.tipoFila); return i
    }
    private func esFavorito(_ r: Int) -> Bool { guard filas.indices.contains(r), case .favorito = filas[r] else { return false }; return true }
    func tableView(_ t: NSTableView, validateDrop i: NSDraggingInfo, proposedRow r: Int, proposedDropOperation o: NSTableView.DropOperation) -> NSDragOperation {
        let entre = o == .above && Ajustes.yo.verFavoritos && r >= 1 && r <= Ajustes.yo.favoritos.count + 1
        if i.draggingPasteboard.string(forType: Self.tipoFila) != nil { return entre ? .move : [] }
        if entre { return .link }
        if o == .on, filas.indices.contains(r), case .seccion(.papelera) = filas[r] { return Ventana.paraPapelera(i).isEmpty ? [] : i.draggingSourceOperationMask.contains(.move) ? .move : .generic }
        guard o == .on, let d = destino(r) else { return [] }
        return ventana?.activo.operacion(i, d) ?? []
    }
    private func destino(_ r: Int) -> URL? {
        guard filas.indices.contains(r) else { return nil }
        switch filas[r] { case .favorito(let u): return u; case .disco(let d): return d.url; default: return nil }
    }
    func tableView(_ t: NSTableView, acceptDrop i: NSDraggingInfo, row r: Int, dropOperation o: NSTableView.DropOperation) -> Bool {
        var f = Ajustes.yo.favoritos
        if let s = i.draggingPasteboard.string(forType: Self.tipoFila), let de = Int(s) {
            guard f.indices.contains(de - 1) else { return false }
            let u = f.remove(at: de - 1)
            f.insert(u, at: min(f.count, max(0, r - 1 - (de < r ? 1 : 0))))
            Ajustes.yo.favoritos = f
            return true
        }
        if o == .above {
            let n = (i.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).filter { u in u.hasDirectoryPath && !f.contains { $0.path == u.path } }
            guard !n.isEmpty else { return false }
            f.insert(contentsOf: n, at: min(f.count, max(0, r - 1)))
            Ajustes.yo.favoritos = f
            return true
        }
        if filas.indices.contains(r), case .seccion(.papelera) = filas[r] { ventana?.enviarAPapelera(Ventana.paraPapelera(i)); return true }
        guard let d = destino(r) else { return false }
        return ventana?.activo.soltar(i, d) ?? false
    }
}

extension Ajustes {
    func setValorVer(_ k: String, _ v: Bool) {
        switch k { case "verFavoritos": verFavoritos = v; case "verDiscos": verDiscos = v; default: verEtiquetas = v }
    }
}

/// Elemento de menú con cierre.
final class MenuCierre: NSMenuItem {
    private let f: () -> Void
    init(_ t: String, _ f: @escaping () -> Void) {
        self.f = f
        super.init(title: t, action: #selector(hacer), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func hacer() { f() }
}
