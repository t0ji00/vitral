import AppKit
import Nucleo

final class CabeceraCelda: NSTableHeaderCell {
    var sentido: Bool?
    override func draw(withFrame f: NSRect, in v: NSView) { drawInterior(withFrame: f, in: v) }
    override func drawInterior(withFrame f: NSRect, in v: NSView) {
        let a: [NSAttributedString.Key: Any] = [.font: Tema.redonda(11, .semibold), .foregroundColor: sentido == nil ? Tema.secundario : Tema.texto]
        let s = NSAttributedString(string: stringValue + (sentido == nil ? "" : (sentido! ? "  ↑" : "  ↓")), attributes: a)
        let t = s.size()
        let x = alignment == .right ? f.maxX - t.width - 8 : f.minX + 6
        s.draw(at: NSPoint(x: x, y: f.midY - t.height / 2))
    }
    override func highlight(_ h: Bool, withFrame f: NSRect, in v: NSView) { drawInterior(withFrame: f, in: v) }
}
final class Cabecera: NSTableHeaderView {
    override func draw(_ r: NSRect) {
        guard let t = tableView else { return }
        for i in t.tableColumns.indices where !t.tableColumns[i].isHidden { t.tableColumns[i].headerCell.draw(withFrame: headerRect(ofColumn: i), in: self) }
        Tema.linea.setFill()
        NSRect(x: 12, y: bounds.maxY - 1, width: bounds.width - 24, height: 1).fill()
    }
}

final class VistaLista: NSView, VistaElementos, NSTableViewDataSource, NSTableViewDelegate {
    let tabla = Tabla()
    private var lista: [Elemento] = []
    private weak var panel: Panel?
    private var callada = false
    var principal: NSView { tabla }
    var conUbicacion = false { didSet { tabla.tableColumn(withIdentifier: .init("ubicacion"))?.isHidden = !conUbicacion; tabla.tableColumn(withIdentifier: .init("tipo"))?.isHidden = conUbicacion || bounds.width < 620; anchoPrevio = 0; needsLayout = true } }

    init(_ p: Panel) {
        panel = p
        super.init(frame: .zero)
        tabla.panel = p
        for (id, t, w, min) in [("nombre", "Nombre", 260.0, 140.0), ("modificado", "Modificado", 142, 90), ("tamano", "Tamaño", 78, 60), ("tipo", "Tipo", 150, 70), ("ubicacion", "Ubicación", 200, 80)] {
            let c = NSTableColumn(identifier: .init(id))
            let h = CabeceraCelda(textCell: t)
            h.alignment = id == "tamano" ? .right : .left
            c.headerCell = h; c.width = w; c.minWidth = min
            c.resizingMask = id == "nombre" ? [.autoresizingMask, .userResizingMask] : .userResizingMask
            c.isHidden = id == "ubicacion"
            tabla.addTableColumn(c)
        }
        tabla.headerView = Cabecera(frame: NSRect(x: 0, y: 0, width: 100, height: 26))
        tabla.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tabla.rowHeight = 27; tabla.intercellSpacing = NSSize(width: 0, height: 0)
        tabla.backgroundColor = .clear; tabla.style = .plain
        tabla.allowsMultipleSelection = true
        tabla.dataSource = self; tabla.delegate = self
        tabla.target = self; tabla.doubleAction = #selector(doble)
        tabla.registerForDraggedTypes(Panel.tiposArrastre)
        tabla.setDraggingSourceOperationMask(mascaraArrastre, forLocal: false)
        tabla.setDraggingSourceOperationMask(mascaraArrastre, forLocal: true)
        tabla.setAccessibilityLabel("Archivos")
        let s = desplazador(tabla)
        s.automaticallyAdjustsContentInsets = false
        s.llenar(self)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// La columna del nombre ocupa lo que sobra; en paneles estrechos se quita la del tipo.
    override func layout() {
        super.layout()
        guard bounds.width > 0 else { return }
        tabla.tableColumn(withIdentifier: .init("tipo"))?.isHidden = conUbicacion || bounds.width < 620
        // Si hay sitio, el tipo se ensancha para no cortar los nombres largos.
        if bounds.width != anchoPrevio, let t = tabla.tableColumn(withIdentifier: .init("tipo")), !t.isHidden { t.width = min(230, max(150, bounds.width * 0.2)) }
        let otras = tabla.tableColumns.dropFirst().filter { !$0.isHidden }.reduce(0) { $0 + $1.width }
        let w = max(140, bounds.width - otras - 2)
        if abs(tabla.tableColumns[0].width - w) > 0.5, bounds.width != anchoPrevio { tabla.tableColumns[0].width = w }
        anchoPrevio = bounds.width
    }
    private var anchoPrevio: CGFloat = 0

    @objc private func doble() { if tabla.clickedRow >= 0 { panel?.abrirSeleccion() } }

    var seleccion: [Elemento] { tabla.selectedRowIndexes.filter { $0 < lista.count }.map { lista[$0] } }

    func mostrar(_ l: [Elemento], seleccion s: Set<String>, arriba: Bool) {
        callada = true
        lista = l
        for c in tabla.tableColumns {
            (c.headerCell as? CabeceraCelda)?.sentido = panel.flatMap { $0.pestana.orden.rawValue == c.identifier.rawValue ? $0.pestana.ascendente : nil }
        }
        tabla.headerView?.needsDisplay = true
        tabla.reloadData()
        seleccionar(s, revelar: false)
        if arriba { tabla.scroll(NSPoint(x: 0, y: -(tabla.headerView?.frame.height ?? 0))) }
        callada = false
    }
    func seleccionar(_ r: Set<String>, revelar: Bool) {
        let i = r.isEmpty ? IndexSet() : IndexSet(lista.indices.filter { r.contains(lista[$0].url.path) })
        tabla.selectRowIndexes(i, byExtendingSelection: false)
        if revelar, let f = i.first { tabla.scrollRowToVisible(f) }
    }
    func repintarSeleccion() {
        tabla.enumerateAvailableRowViews { v, _ in (v as? FilaPildora)?.pintarCeldas(); v.needsDisplay = true }
    }
    private func celda(_ e: Elemento) -> CeldaNombre? {
        guard let f = lista.firstIndex(of: e) else { return nil }
        tabla.scrollRowToVisible(f)
        return tabla.view(atColumn: 0, row: f, makeIfNecessary: true) as? CeldaNombre
    }
    func marcoNombre(_ e: Elemento) -> (NSView, NSRect)? {
        guard let c = celda(e) else { return nil }
        let r = c.convert(NSRect(x: 34, y: 2, width: c.bounds.width - 38, height: c.bounds.height - 4), to: tabla)
        return (tabla, r)
    }
    func marcoImagen(_ e: Elemento) -> (NSView, NSRect)? { celda(e).map { ($0.icono, $0.icono.marco) } }

    // MARK: Tabla
    func numberOfRows(in t: NSTableView) -> Int { lista.count }
    func tableView(_ t: NSTableView, rowViewForRow r: Int) -> NSTableRowView? {
        let id = NSUserInterfaceItemIdentifier("fila")
        let v = t.makeView(withIdentifier: id, owner: nil) as? FilaPildora ?? { let f = FilaPildora(); f.identifier = id; f.panel = panel; return f }()
        return v
    }
    func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        guard let c, row < lista.count else { return nil }
        let e = lista[row]
        if c.identifier.rawValue == "nombre" {
            let v = t.makeView(withIdentifier: c.identifier, owner: nil) as? CeldaNombre ?? { let x = CeldaNombre(flecha: false); x.identifier = c.identifier; return x }()
            v.poner(e, conFlecha: false)
            return v
        }
        let v = t.makeView(withIdentifier: c.identifier, owner: nil) as? CeldaTexto ?? { let x = CeldaTexto(derecha: c.identifier.rawValue == "tamano"); x.identifier = c.identifier; return x }()
        switch c.identifier.rawValue {
        case "modificado": v.texto.stringValue = Formato.fecha(e.modificado)
        case "tamano": v.texto.stringValue = e.esCarpeta || e.esPaquete ? "—" : Formato.bytes(e.tamano)
        case "tipo": v.texto.stringValue = e.tipo
        default: v.texto.stringValue = Formato.ruta(e.url.deletingLastPathComponent())
        }
        return v
    }
    func tableViewSelectionDidChange(_ n: Notification) { if !callada { panel?.seleccionCambio() } }
    func tableView(_ t: NSTableView, didClick c: NSTableColumn) { if let o = Orden(rawValue: c.identifier.rawValue) { panel?.ordenar(o) } }
    func tableView(_ t: NSTableView, typeSelectStringFor c: NSTableColumn?, row: Int) -> String? { c?.identifier.rawValue == "nombre" ? lista[row].visible : nil }

    // MARK: Arrastre
    func tableView(_ t: NSTableView, pasteboardWriterForRow r: Int) -> NSPasteboardWriting? { lista[r].url as NSURL }
    func tableView(_ t: NSTableView, validateDrop i: NSDraggingInfo, proposedRow r: Int, proposedDropOperation o: NSTableView.DropOperation) -> NSDragOperation {
        guard let panel else { return [] }
        let fila = t.row(at: t.convert(i.draggingLocation, from: nil))
        if fila >= 0, lista[fila].esCarpeta { t.setDropRow(fila, dropOperation: .on); return panel.operacion(i, lista[fila].url) }
        t.setDropRow(-1, dropOperation: .on)
        return panel.carpetaDestino.map { panel.operacion(i, $0) } ?? []
    }
    func tableView(_ t: NSTableView, acceptDrop i: NSDraggingInfo, row r: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let panel, let d = r >= 0 ? lista[r].url : panel.carpetaDestino else { return false }
        return panel.soltar(i, d)
    }
}
