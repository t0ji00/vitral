import AppKit
import Nucleo

/// Rejilla de celdas iguales: la posición se calcula, no se guarda, así que da igual cuántos archivos haya.
final class Rejilla: NSCollectionViewLayout {
    var celda = NSSize(width: 118, height: 124)
    private(set) var columnas = 1
    private var ancho: CGFloat = 0
    private let margen: CGFloat = 10
    private var total: Int { collectionView?.numberOfSections == 1 ? collectionView!.numberOfItems(inSection: 0) : 0 }
    override func prepare() {
        super.prepare()
        ancho = max(0, (collectionView?.enclosingScrollView?.contentView.bounds.width ?? collectionView?.bounds.width ?? 0) - margen * 2)
        columnas = max(1, Int(ancho / celda.width))
    }
    override var collectionViewContentSize: NSSize {
        NSSize(width: ancho + margen * 2, height: CGFloat((total + columnas - 1) / columnas) * celda.height + margen * 2)
    }
    private func marco(_ i: Int) -> NSRect {
        let paso = ancho / CGFloat(columnas)
        return NSRect(x: margen + CGFloat(i % columnas) * paso + (paso - celda.width) / 2, y: margen + CGFloat(i / columnas) * celda.height, width: celda.width, height: celda.height)
    }
    override func layoutAttributesForItem(at p: IndexPath) -> NSCollectionViewLayoutAttributes? {
        let a = NSCollectionViewLayoutAttributes(forItemWith: p)
        a.frame = marco(p.item)
        return a
    }
    override func layoutAttributesForElements(in r: NSRect) -> [NSCollectionViewLayoutAttributes] {
        let n = total
        guard n > 0 else { return [] }
        let a = max(0, Int((r.minY - margen) / celda.height)) * columnas
        let b = min(n, (Int(max(0, r.maxY - margen) / celda.height) + 1) * columnas)
        guard a < b else { return [] }
        return (a..<b).compactMap { layoutAttributesForItem(at: IndexPath(item: $0, section: 0)) }
    }
    override func shouldInvalidateLayout(forBoundsChange r: NSRect) -> Bool { abs(r.width - margen * 2 - ancho) > 0.5 }
    override func layoutAttributesForDropTarget(at p: NSPoint) -> NSCollectionViewLayoutAttributes? {
        layoutAttributesForElements(in: NSRect(x: p.x, y: p.y, width: 1, height: 1)).first { $0.frame.contains(p) }
    }
    override func layoutAttributesForInterItemGap(before p: IndexPath) -> NSCollectionViewLayoutAttributes? { nil }
}

final class CeldaIcono: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("icono")
    let icono = VistaIcono()
    let nombre = NSTextField(wrappingLabelWithString: "")
    let puntos = Puntos()
    weak var panel: Panel?
    private var alto: NSLayoutConstraint!

    private final class Base: NSView {
        weak var item: CeldaIcono?
        override var isFlipped: Bool { true }
        override func draw(_ r: NSRect) {
            guard let item else { return }
            let diana = item.highlightState == .asDropTarget
            let marcada = item.isSelected && item.highlightState != .forDeselection || item.highlightState == .forSelection
            guard marcada || diana else { return }
            let i = item.icono.frame.insetBy(dx: -7, dy: -5)
            (diana ? Tema.acento.withAlphaComponent(0.3) : Tema.relleno).setFill()
            NSBezierPath(roundedRect: i, xRadius: 13, yRadius: 13).fill()
            let t = item.nombre.frame, m = item.nombre.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: t.width, height: 200)) ?? t.size
            let w = min(t.width + 6, m.width + 12), lineas = min(m.height, t.height)
            Tarjeta.pildora(NSRect(x: t.midX - w / 2, y: t.minY - 2, width: w, height: lineas + 4), min(10, (lineas + 4) / 2), apagada: !(item.panel?.fuerte ?? true))
        }
    }
    override func loadView() {
        let b = Base(); b.item = self
        view = b
        nombre.alignment = .center; nombre.font = .systemFont(ofSize: 12); nombre.maximumNumberOfLines = 2
        nombre.cell?.truncatesLastVisibleLine = true
        nombre.cell?.wraps = true
        nombre.lineBreakMode = .byWordWrapping
        nombre.isSelectable = false
        [icono, nombre, puntos].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; b.addSubview($0) }
        NotificationCenter.default.addObserver(self, selector: #selector(atenuar), name: Corte.cambio, object: nil)
        alto = icono.heightAnchor.constraint(equalToConstant: 72)
        NSLayoutConstraint.activate([
            icono.topAnchor.constraint(equalTo: b.topAnchor, constant: 9), icono.centerXAnchor.constraint(equalTo: b.centerXAnchor), alto,
            icono.widthAnchor.constraint(equalTo: icono.heightAnchor),
            nombre.topAnchor.constraint(equalTo: icono.bottomAnchor, constant: 9), nombre.centerXAnchor.constraint(equalTo: b.centerXAnchor),
            nombre.widthAnchor.constraint(equalTo: b.widthAnchor, constant: -10),
            puntos.bottomAnchor.constraint(equalTo: icono.bottomAnchor, constant: 2), puntos.trailingAnchor.constraint(equalTo: icono.trailingAnchor, constant: 2),
        ])
    }
    func poner(_ e: Elemento, lado: CGFloat, _ p: Panel?) {
        panel = p
        alto.constant = lado
        icono.poner(e, lado: lado)
        nombre.stringValue = e.visible
        view.toolTip = e.visible
        puntos.colores = e.etiquetas.prefix(3).map(Entorno.colorEtiqueta)
        view.setAccessibilityLabel(e.visible)
        atenuar(); pintar()
    }
    @objc private func atenuar() { view.alphaValue = icono.elemento.map { Corte.yo.contiene($0.url) } == true ? 0.4 : 1 }
    override func prepareForReuse() { super.prepareForReuse(); icono.poner(nil, lado: 0) }
    func pintar() {
        nombre.textColor = isSelected && (panel?.fuerte ?? true) ? Tema.sobreAcento : (icono.elemento?.oculto == true ? Tema.secundario : Tema.texto)
        view.needsDisplay = true
    }
    override var isSelected: Bool { didSet { pintar() } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { view.needsDisplay = true } }
}

final class Coleccion: NSCollectionView {
    weak var panel: Panel?
    var mover: ((NSEvent) -> Bool)?
    override func keyDown(with e: NSEvent) {
        if panel?.tecla(e) == true || mover?(e) == true { return }
        super.keyDown(with: e)
    }
    override func becomeFirstResponder() -> Bool { panel?.activar(); return super.becomeFirstResponder() }
    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: e)
        if e.clickCount == 2, indexPathForItem(at: convert(e.locationInWindow, from: nil)) != nil { panel?.abrirSeleccion() }
    }
    override func menu(for e: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        if let i = indexPathForItem(at: convert(e.locationInWindow, from: nil)) {
            if !selectionIndexPaths.contains(i) { selectionIndexPaths = [i] }
        } else { selectionIndexPaths = [] }
        panel?.seleccionCambio()
        return panel?.menuContextual()
    }
}

final class VistaIconos: NSView, VistaElementos, NSCollectionViewDataSource, NSCollectionViewDelegate {
    let col = Coleccion()
    private let rejilla = Rejilla()
    private var lista: [Elemento] = []
    private weak var panel: Panel?
    private var ancla = 0, foco = 0
    private var escrito = "", ultima = Date.distantPast
    var principal: NSView { col }
    private var lado: CGFloat { CGFloat(Ajustes.yo.icono) }

    init(_ p: Panel) {
        panel = p
        super.init(frame: .zero)
        col.panel = p
        col.collectionViewLayout = rejilla
        col.backgroundColors = [.clear]
        col.isSelectable = true; col.allowsMultipleSelection = true; col.allowsEmptySelection = true
        col.register(CeldaIcono.self, forItemWithIdentifier: CeldaIcono.id)
        col.dataSource = self; col.delegate = self
        col.registerForDraggedTypes(Panel.tiposArrastre)
        col.setDraggingSourceOperationMask(mascaraArrastre, forLocal: false)
        col.setDraggingSourceOperationMask(mascaraArrastre, forLocal: true)
        col.setAccessibilityLabel("Archivos")
        col.mover = { [weak self] in self?.tecla($0) ?? false }
        desplazador(col).llenar(self)
    }
    required init?(coder: NSCoder) { fatalError() }

    var seleccion: [Elemento] { col.selectionIndexPaths.map(\.item).sorted().filter { $0 < lista.count }.map { lista[$0] } }

    func mostrar(_ l: [Elemento], seleccion s: Set<String>, arriba: Bool) {
        lista = l
        rejilla.celda = NSSize(width: max(96, lado + 46), height: lado + 54)
        rejilla.invalidateLayout()
        col.reloadData()
        seleccionar(s, revelar: false)
        if arriba { ancla = 0; foco = 0; col.scroll(.zero) }
    }
    func seleccionar(_ r: Set<String>, revelar: Bool) {
        let i = r.isEmpty ? [] : lista.indices.filter { r.contains(lista[$0].url.path) }
        col.selectionIndexPaths = Set(i.map { IndexPath(item: $0, section: 0) })
        if let f = i.first { ancla = f; foco = f; if revelar { ver(f) } }
        repintarSeleccion()
    }
    func repintarSeleccion() { col.visibleItems().forEach { ($0 as? CeldaIcono)?.pintar() } }
    private func ver(_ i: Int) { if let a = rejilla.layoutAttributesForItem(at: IndexPath(item: i, section: 0)) { col.scrollToVisible(a.frame) } }

    /// Flechas (con mayúsculas amplían la selección) y saltar escribiendo el principio del nombre.
    private func tecla(_ e: NSEvent) -> Bool {
        let m = e.modifierFlags.intersection([.command, .option, .control])
        guard m.isEmpty, !lista.isEmpty else { return false }
        let c = rejilla.columnas
        let paso: Int
        switch e.keyCode {
        case 123: paso = -1
        case 124: paso = 1
        case 125: paso = c
        case 126: paso = -c
        case 48, 53: return false
        default:
            guard let t = e.characters, let u = t.unicodeScalars.first, u.value >= 32, u.value < 0xF700, u.value != 127 else { return false }
            escrito = Date().timeIntervalSince(ultima) > 1 ? t : escrito + t
            ultima = Date()
            if let i = lista.firstIndex(where: { $0.visible.range(of: escrito, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil }) { elegir(i, ampliar: false) }
            return true
        }
        if let i = col.selectionIndexPaths.map(\.item).sorted().first, !col.selectionIndexPaths.contains(IndexPath(item: foco, section: 0)) { foco = i; ancla = i }
        if col.selectionIndexPaths.isEmpty { elegir(0, ampliar: false); return true }
        let n = foco + paso
        if n >= 0, n < lista.count { elegir(n, ampliar: e.modifierFlags.contains(.shift)) }
        else if paso == c, foco / c < (lista.count - 1) / c { elegir(lista.count - 1, ampliar: e.modifierFlags.contains(.shift)) }
        return true
    }
    private func elegir(_ i: Int, ampliar: Bool) {
        foco = i
        if !ampliar { ancla = i }
        col.selectionIndexPaths = Set((min(ancla, i)...max(ancla, i)).map { IndexPath(item: $0, section: 0) })
        ver(i)
        repintarSeleccion()
        panel?.seleccionCambio()
    }

    private func item(_ e: Elemento) -> CeldaIcono? {
        guard let i = lista.firstIndex(of: e) else { return nil }
        ver(i); col.layoutSubtreeIfNeeded()
        return col.item(at: i) as? CeldaIcono
    }
    func marcoNombre(_ e: Elemento) -> (NSView, NSRect)? {
        guard let c = item(e) else { return nil }
        let f = c.nombre.frame
        return (col, c.view.convert(NSRect(x: 2, y: f.minY - 3, width: c.view.bounds.width - 4, height: 22), to: col))
    }
    func marcoImagen(_ e: Elemento) -> (NSView, NSRect)? { item(e).map { ($0.icono, $0.icono.marco) } }

    func collectionView(_ c: NSCollectionView, numberOfItemsInSection s: Int) -> Int { lista.count }
    func collectionView(_ c: NSCollectionView, itemForRepresentedObjectAt p: IndexPath) -> NSCollectionViewItem {
        let i = c.makeItem(withIdentifier: CeldaIcono.id, for: p) as! CeldaIcono
        i.poner(lista[p.item], lado: lado, panel)
        return i
    }
    func collectionView(_ c: NSCollectionView, didSelectItemsAt s: Set<IndexPath>) { if s.count == 1, let i = s.first?.item { ancla = i; foco = i }; panel?.seleccionCambio() }
    func collectionView(_ c: NSCollectionView, didDeselectItemsAt s: Set<IndexPath>) { panel?.seleccionCambio() }

    func collectionView(_ c: NSCollectionView, canDragItemsAt s: Set<IndexPath>, with e: NSEvent) -> Bool { true }
    func collectionView(_ c: NSCollectionView, pasteboardWriterForItemAt p: IndexPath) -> NSPasteboardWriting? { lista[p.item].url as NSURL }
    func collectionView(_ c: NSCollectionView, validateDrop i: NSDraggingInfo, proposedIndexPath p: AutoreleasingUnsafeMutablePointer<NSIndexPath>, dropOperation o: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
        guard let panel else { return [] }
        if let x = c.indexPathForItem(at: c.convert(i.draggingLocation, from: nil)), lista[x.item].esCarpeta {
            p.pointee = x as NSIndexPath; o.pointee = .on
            return panel.operacion(i, lista[x.item].url)
        }
        p.pointee = IndexPath(item: lista.count, section: 0) as NSIndexPath; o.pointee = .before
        return panel.carpetaDestino.map { panel.operacion(i, $0) } ?? []
    }
    func collectionView(_ c: NSCollectionView, acceptDrop i: NSDraggingInfo, indexPath p: IndexPath, dropOperation o: NSCollectionView.DropOperation) -> Bool {
        guard let panel, let d = o == .on && p.item < lista.count ? lista[p.item].url : panel.carpetaDestino else { return false }
        return panel.soltar(i, d)
    }
}
