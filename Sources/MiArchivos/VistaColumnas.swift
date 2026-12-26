import AppKit
import Nucleo

/// Una columna: una tabla de una sola carpeta.
final class Columna: NSView, NSTableViewDataSource, NSTableViewDelegate {
    let url: URL
    let tabla = Tabla()
    private(set) var lista: [Elemento] = []
    private weak var dueno: VistaColumnas?
    private weak var panel: Panel?
    private var gen = 0
    var callada = false
    var alCargar: (() -> Void)?

    init(_ u: URL, _ d: VistaColumnas, _ p: Panel) {
        url = u; dueno = d; panel = p
        super.init(frame: .zero)
        tabla.panel = p
        let c = NSTableColumn(identifier: .init("nombre")); c.resizingMask = .autoresizingMask
        tabla.addTableColumn(c); tabla.headerView = nil
        tabla.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tabla.rowHeight = 27; tabla.intercellSpacing = .zero; tabla.backgroundColor = .clear; tabla.style = .plain
        tabla.allowsMultipleSelection = true
        tabla.dataSource = self; tabla.delegate = self
        tabla.target = self; tabla.doubleAction = #selector(doble)
        tabla.registerForDraggedTypes(Panel.tiposArrastre)
        tabla.setDraggingSourceOperationMask(mascaraArrastre, forLocal: false)
        tabla.setAccessibilityLabel(u.lastPathComponent)
        tabla.alTeclear = { [weak self] e in
            guard let self, e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return false }
            if e.keyCode == 124 { self.dueno?.derecha(self); return true }
            if e.keyCode == 123 { self.dueno?.izquierda(self); return true }
            return false
        }
        desplazador(tabla).llenar(self, NSEdgeInsets(top: 6, left: 0, bottom: 0, right: 1))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ r: NSRect) { Tema.linea.setFill(); NSRect(x: bounds.maxX - 1, y: 8, width: 1, height: bounds.height - 16).fill() }

    var seleccion: [Elemento] { tabla.selectedRowIndexes.filter { $0 < lista.count }.map { lista[$0] } }
    func cargar(_ marcar: Set<String>? = nil) {
        gen += 1
        let g = gen, u = url, p = panel?.pestana, oc = Ajustes.yo.ocultos, cp = Ajustes.yo.carpetasPrimero
        let o = p?.orden ?? .nombre, asc = p?.ascendente ?? true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let l = Listado.ordenar((try? Listado.leer(u, ocultos: oc)) ?? [], por: o, ascendente: asc, carpetasPrimero: cp)
            DispatchQueue.main.async {
                guard let self, self.gen == g else { return }
                let s = marcar ?? Set(self.seleccion.map(\.url.path))
                self.callada = true
                self.lista = l
                self.tabla.reloadData()
                self.marcar(s)
                self.callada = false
                self.alCargar?(); self.alCargar = nil
                self.dueno?.cargada(self)
            }
        }
    }
    func marcar(_ s: Set<String>, revelar: Bool = false) {
        let antes = callada
        callada = true
        let i = IndexSet(lista.indices.filter { s.contains(lista[$0].url.path) })
        tabla.selectRowIndexes(i, byExtendingSelection: false)
        if revelar || !s.isEmpty, let f = i.first { tabla.scrollRowToVisible(f) }
        callada = antes
    }
    @objc private func doble() { if tabla.clickedRow >= 0, let e = seleccion.first, !e.esCarpeta { panel?.abrirSeleccion() } }

    func numberOfRows(in t: NSTableView) -> Int { lista.count }
    func tableView(_ t: NSTableView, rowViewForRow r: Int) -> NSTableRowView? { let f = FilaPildora(); f.panel = panel; f.sangria = 5; return f }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("c")
        let v = t.makeView(withIdentifier: id, owner: nil) as? CeldaNombre ?? { let x = CeldaNombre(flecha: true); x.identifier = id; return x }()
        v.poner(lista[row], conFlecha: true)
        return v
    }
    func tableViewSelectionDidChange(_ n: Notification) { if !callada { dueno?.cambio(self) } }
    func tableView(_ t: NSTableView, typeSelectStringFor c: NSTableColumn?, row: Int) -> String? { lista[row].visible }
    func tableView(_ t: NSTableView, pasteboardWriterForRow r: Int) -> NSPasteboardWriting? { lista[r].url as NSURL }
    func tableView(_ t: NSTableView, validateDrop i: NSDraggingInfo, proposedRow r: Int, proposedDropOperation o: NSTableView.DropOperation) -> NSDragOperation {
        let f = t.row(at: t.convert(i.draggingLocation, from: nil))
        if f >= 0, lista[f].esCarpeta { t.setDropRow(f, dropOperation: .on); return panel?.operacion(i, lista[f].url) ?? [] }
        t.setDropRow(-1, dropOperation: .on)
        return panel?.operacion(i, url) ?? []
    }
    func tableView(_ t: NSTableView, acceptDrop i: NSDraggingInfo, row r: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        panel?.soltar(i, r >= 0 ? lista[r].url : url) ?? false
    }
}

final class VistaColumnas: NSView, VistaElementos {
    private weak var panel: Panel?
    private(set) var columnas: [Columna] = []
    private let fila = NSView()
    private var desp: NSScrollView!
    private let ancho: CGFloat = 220
    private weak var activa: Columna?

    init(_ p: Panel) {
        panel = p
        super.init(frame: .zero)
        desp = desplazador(fila, horizontal: true)
        desp.llenar(self)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); colocar() }
    /// Vista previa como última columna, al elegir un archivo.
    private(set) var previa: NSView?
    func alojar(_ p: NSView?) {
        if let q = previa, q !== p, q.superview === fila { q.removeFromSuperview() }
        previa = p
        guard let p else { return colocar() }
        guard p.superview !== fila else { return }
        p.removeFromSuperview(); p.translatesAutoresizingMaskIntoConstraints = true; fila.addSubview(p); colocar()
    }
    var conPrevia: Bool { let s = seleccion; return previa != nil && previa?.superview === fila && !s.isEmpty && !(s.count == 1 && s[0].esCarpeta) }
    func ajustarPrevia() { let antes = previa?.isHidden; colocar(); if conPrevia, antes != false, let p = previa { fila.scrollToVisible(p.frame) } }
    private func colocar() {
        let h = desp.contentView.bounds.height
        let total = CGFloat(columnas.count) * ancho, visible = desp.contentView.bounds.width, con = conPrevia
        // Ocupa lo que quede libre, sin bajar del ancho elegido ni estirarse demasiado.
        let mia: CGFloat = con ? min(max(CGFloat(Ajustes.yo.anchoInfo), visible - total), 460) : 0
        fila.frame = NSRect(x: 0, y: 0, width: max(visible, total + mia), height: h)
        if previa?.superview === fila { previa?.isHidden = !con }
        if con { previa?.frame = NSRect(x: total, y: 0, width: mia, height: h) }
        for (i, c) in columnas.enumerated() { c.frame = NSRect(x: CGFloat(i) * ancho, y: 0, width: ancho, height: h) }
    }

    var carpetas: [URL] { columnas.map(\.url) }
    var principal: NSView { (activa ?? columnas.last)?.tabla ?? self }
    var seleccion: [Elemento] {
        if let a = activa, !a.seleccion.isEmpty { return a.seleccion }
        return columnas.last { !$0.seleccion.isEmpty }?.seleccion ?? []
    }

    /// Muestra la carpeta actual. Si ya se ve en la cadena de columnas, la conserva.
    func ir(_ u: URL) {
        if columnas.last?.url.path == u.path { return }
        cortar(0)
        anadir(u)
    }
    private func cortar(_ n: Int) {
        while columnas.count > n { columnas.removeLast().removeFromSuperview() }
    }
    @discardableResult private func anadir(_ u: URL, _ marcar: Set<String>? = nil) -> Columna? {
        guard let panel else { return nil }
        let c = Columna(u, self, panel)
        columnas.append(c)
        fila.addSubview(c)
        colocar()
        c.cargar(marcar)
        fila.scrollToVisible(c.frame)
        return c
    }
    func cambio(_ c: Columna) {
        guard let i = columnas.firstIndex(where: { $0 === c }) else { return }
        activa = c
        cortar(i + 1)
        let s = c.seleccion
        if s.count == 1, s[0].esCarpeta { anadir(s[0].url) }
        panel?.columnaActual(columnas.last!.url)
        panel?.seleccionCambio()
        repintarSeleccion()
    }
    func cargada(_ c: Columna) { panel?.seleccionCambio() }
    func derecha(_ c: Columna) {
        guard let i = columnas.firstIndex(where: { $0 === c }), i + 1 < columnas.count else { return }
        let n = columnas[i + 1]
        guard !n.lista.isEmpty else { return }
        window?.makeFirstResponder(n.tabla)
        if n.seleccion.isEmpty { n.tabla.selectRowIndexes([0], byExtendingSelection: false) }
    }
    func izquierda(_ c: Columna) {
        guard let i = columnas.firstIndex(where: { $0 === c }), i > 0 else { return }
        window?.makeFirstResponder(columnas[i - 1].tabla)
        cambio(columnas[i - 1])
    }
    func recargar(_ urls: [URL]?, marcar: Set<String>? = nil) {
        for c in columnas where urls == nil || urls!.contains(where: { $0.path == c.url.path }) {
            let m = marcar.flatMap { s in let x = s.filter { ($0 as NSString).deletingLastPathComponent == c.url.path }; return x.isEmpty ? nil : x }
            if m != nil { activa = c }
            c.cargar(m)
        }
    }
    func mostrar(_ lista: [Elemento], seleccion: Set<String>, arriba: Bool) { recargar(nil, marcar: seleccion.isEmpty ? nil : seleccion) }
    func seleccionar(_ r: Set<String>, revelar: Bool) {
        for c in columnas where c.lista.contains(where: { r.contains($0.url.path) }) { activa = c; c.marcar(r, revelar: revelar) }
        repintarSeleccion()
    }
    func repintarSeleccion() {
        for c in columnas { c.tabla.enumerateAvailableRowViews { v, _ in (v as? FilaPildora)?.pintarCeldas(); v.needsDisplay = true } }
    }
    private func celda(_ e: Elemento) -> (Columna, CeldaNombre)? {
        for c in columnas { if let f = c.lista.firstIndex(of: e), let v = c.tabla.view(atColumn: 0, row: f, makeIfNecessary: true) as? CeldaNombre { return (c, v) } }
        return nil
    }
    func marcoNombre(_ e: Elemento) -> (NSView, NSRect)? {
        guard let (c, v) = celda(e) else { return nil }
        return (c.tabla, v.convert(NSRect(x: 34, y: 2, width: v.bounds.width - 44, height: v.bounds.height - 4), to: c.tabla))
    }
    func marcoImagen(_ e: Elemento) -> (NSView, NSRect)? { celda(e).map { ($0.1.icono, $0.1.icono.marco) } }
    /// Para las capturas y pruebas: abre una cadena de carpetas.
    func abrirCadena(_ urls: [URL]) {
        cortar(0)
        for (i, u) in urls.enumerated() { anadir(u, i + 1 < urls.count ? [urls[i + 1].path] : nil) }
    }
}
