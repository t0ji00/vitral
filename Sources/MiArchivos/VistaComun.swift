import AppKit
import Nucleo

/// Lo que cada forma de ver una carpeta ofrece al panel.
protocol VistaElementos: NSView {
    var seleccion: [Elemento] { get }
    var principal: NSView { get }
    func mostrar(_ lista: [Elemento], seleccion: Set<String>, arriba: Bool)
    func seleccionar(_ rutas: Set<String>, revelar: Bool)
    /// Rectángulo del nombre (para editarlo) y de la imagen, en coordenadas de `documento`.
    func marcoNombre(_ e: Elemento) -> (NSView, NSRect)?
    func marcoImagen(_ e: Elemento) -> (NSView, NSRect)?
    func repintarSeleccion()
}

/// Teclas y menú que comparten tabla y rejilla.
extension Panel {
    /// Devuelve true si la tecla se atendió.
    func tecla(_ e: NSEvent) -> Bool {
        let m = e.modifierFlags.intersection([.command, .option, .control, .shift])
        guard m.isEmpty else { return false }
        switch e.keyCode {
        case 49 where !escribiendoTipo: ventana?.vistaRapida(nil); return true
        case 53 where !Corte.yo.vigente.isEmpty: Corte.yo.anular(vaciar: true); return true
        case 36, 76: renombrarSeleccion(); return true
        default: return false
        }
    }
}

/// Tabla base de lista y columnas.
class Tabla: NSTableView {
    weak var panel: Panel?
    var alTeclear: ((NSEvent) -> Bool)?
    override func keyDown(with e: NSEvent) {
        if alTeclear?(e) == true { return }
        if panel?.tecla(e) == true { return }
        super.keyDown(with: e)
    }
    override func becomeFirstResponder() -> Bool { panel?.activar(); return super.becomeFirstResponder() }
    override func menu(for e: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        let f = row(at: convert(e.locationInWindow, from: nil))
        if f >= 0 { if !selectedRowIndexes.contains(f) { selectRowIndexes([f], byExtendingSelection: false) } } else { deselectAll(nil) }
        return panel?.menuContextual()
    }
    override func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { mascaraArrastre }
    override func drawGrid(inClipRect r: NSRect) {}
}
let mascaraArrastre: NSDragOperation = [.copy, .move, .generic, .link]

final class FilaPildora: NSTableRowView {
    weak var panel: Panel?
    var sangria: CGFloat = 6
    override var isSelected: Bool { didSet { pintarCeldas() } }
    override var isEmphasized: Bool { didSet { pintarCeldas(); needsDisplay = true } }
    var fuerte: Bool { panel?.fuerte ?? true }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
    override func didAddSubview(_ v: NSView) { super.didAddSubview(v); pintarCeldas() }
    func pintarCeldas() { for v in subviews { (v as? CeldaPintable)?.pintar(seleccionada: isSelected, fuerte: fuerte) } }
    override func drawSelection(in r: NSRect) {
        Tarjeta.pildora(bounds.insetBy(dx: sangria, dy: 1), min(10, bounds.height / 2 - 1), apagada: !fuerte)
    }
    override func drawBackground(in r: NSRect) {}
    override func drawDraggingDestinationFeedback(in r: NSRect) {
        Tema.acento.withAlphaComponent(0.25).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: sangria, dy: 1), xRadius: 10, yRadius: 10).fill()
    }
}

protocol CeldaPintable: AnyObject { func pintar(seleccionada: Bool, fuerte: Bool) }

/// Celda de nombre: icono, nombre, etiquetas y, en columnas, la flecha.
final class CeldaNombre: NSView, CeldaPintable {
    let icono = VistaIcono()
    let nombre = etiqueta("", .systemFont(ofSize: 13))
    let puntos = Puntos()
    let flecha = NSImageView()
    private var apagado = false
    init(flecha conFlecha: Bool) {
        super.init(frame: .zero)
        icono.translatesAutoresizingMaskIntoConstraints = false
        puntos.translatesAutoresizingMaskIntoConstraints = false
        flecha.translatesAutoresizingMaskIntoConstraints = false
        flecha.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9, weight: .bold))
        [icono, nombre, puntos, flecha].forEach(addSubview)
        flecha.isHidden = true
        NotificationCenter.default.addObserver(self, selector: #selector(atenuar), name: Corte.cambio, object: nil)
        NSLayoutConstraint.activate([
            icono.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10), icono.centerYAnchor.constraint(equalTo: centerYAnchor),
            icono.widthAnchor.constraint(equalToConstant: 20), icono.heightAnchor.constraint(equalToConstant: 20),
            nombre.leadingAnchor.constraint(equalTo: icono.trailingAnchor, constant: 7), nombre.centerYAnchor.constraint(equalTo: centerYAnchor),
            puntos.leadingAnchor.constraint(equalTo: nombre.trailingAnchor, constant: 6), puntos.centerYAnchor.constraint(equalTo: centerYAnchor),
            puntos.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: conFlecha ? -24 : -4),
            flecha.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10), flecha.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func poner(_ e: Elemento, conFlecha: Bool) {
        icono.poner(e, lado: 20)
        nombre.stringValue = e.visible
        nombre.toolTip = e.visible
        apagado = e.oculto
        atenuar()
        puntos.colores = e.etiquetas.prefix(3).map(Entorno.colorEtiqueta)
        flecha.isHidden = !(conFlecha && e.esCarpeta)
        setAccessibilityLabel(e.visible)
    }
    /// Lo cortado se ve a medias hasta que se pega.
    @objc private func atenuar() { alphaValue = icono.elemento.map { Corte.yo.contiene($0.url) } == true ? 0.4 : 1 }
    func pintar(seleccionada s: Bool, fuerte f: Bool) {
        nombre.textColor = s && f ? Tema.sobreAcento : (apagado ? Tema.secundario : Tema.texto)
        flecha.contentTintColor = s && f ? Tema.sobreAcento : Tema.secundario
    }
}

final class CeldaTexto: NSView, CeldaPintable {
    let texto = etiqueta("", .monospacedDigitSystemFont(ofSize: 12, weight: .regular), Tema.secundario)
    init(derecha: Bool) {
        super.init(frame: .zero)
        texto.alignment = derecha ? .right : .left
        texto.lineBreakMode = .byTruncatingTail
        addSubview(texto)
        NSLayoutConstraint.activate([texto.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), texto.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
                                     texto.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }
    required init?(coder: NSCoder) { fatalError() }
    func pintar(seleccionada s: Bool, fuerte f: Bool) { texto.textColor = s && f ? Tema.sobreAcento : Tema.secundario }
}

/// Desplazador transparente con barras superpuestas.
func desplazador(_ d: NSView, horizontal: Bool = false) -> NSScrollView {
    let s = NSScrollView()
    s.drawsBackground = false
    s.contentView.drawsBackground = false
    s.hasVerticalScroller = !horizontal; s.hasHorizontalScroller = horizontal
    s.autohidesScrollers = true; s.scrollerStyle = .overlay
    s.documentView = d
    return s
}

/// Campo para editar un nombre en su sitio. Intro o perder el foco confirma; Esc anula.
final class EditorNombre: NSTextField, NSTextFieldDelegate {
    private var fin: ((String?) -> Void)?
    private let original: String
    init(_ nombre: String, esCarpeta: Bool, marco: NSRect, centrado: Bool, _ fin: @escaping (String?) -> Void) {
        original = nombre
        self.fin = fin
        super.init(frame: marco)
        stringValue = nombre
        font = .systemFont(ofSize: centrado ? 12 : 13)
        alignment = centrado ? .center : .left
        isBordered = false; focusRingType = .none
        drawsBackground = true
        backgroundColor = .par(.white, NSColor(hex: 0x24242C)); textColor = Tema.texto
        wantsLayer = true; layer?.cornerRadius = 6; layer?.borderWidth = 1.5; layer?.borderColor = Tema.acento.cgColor
        cell?.isScrollable = true; cell?.usesSingleLineMode = true
        delegate = self
        setAccessibilityLabel("Nuevo nombre")
        let ns = nombre as NSString
        let base = esCarpeta || ns.pathExtension.isEmpty ? ns.length : (ns.deletingPathExtension as NSString).length
        DispatchQueue.main.async { [weak self] in
            guard let self, let w = self.window else { return }
            w.makeFirstResponder(self)
            self.currentEditor()?.selectedRange = NSRange(location: 0, length: base)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    private func cerrar(_ s: String?) {
        guard let f = fin else { return }
        fin = nil
        removeFromSuperview()
        f(s)
    }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.cancelOperation(_:)) { cerrar(nil); return true }
        if s == #selector(NSResponder.insertNewline(_:)) { cerrar(stringValue == original ? nil : stringValue); return true }
        return false
    }
    func controlTextDidEndEditing(_ n: Notification) { cerrar(stringValue == original ? nil : stringValue) }
}
