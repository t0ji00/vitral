import AppKit
import SwiftUI

/// Superficie de cristal: relleno suave y borde de luz que se apaga hacia abajo.
class Tarjeta: NSView {
    var radio = Tema.radio { didSet { needsDisplay = true } }
    var relleno = Tema.tarjeta { didSet { needsDisplay = true } }
    var resaltada = false { didSet { if resaltada != oldValue { needsDisplay = true } } }
    override var isFlipped: Bool { true }
    override func draw(_ r: NSRect) {
        let c = bounds.insetBy(dx: 0.5, dy: 0.5)
        let p = NSBezierPath(roundedRect: c, xRadius: radio, yRadius: radio)
        relleno.setFill(); p.fill()
        Self.borde(c, radio, resaltada ? Tema.acento.withAlphaComponent(0.85) : nil)
    }
    static func borde(_ c: NSRect, _ radio: CGFloat, _ color: NSColor? = nil) {
        let p = NSBezierPath(roundedRect: c, xRadius: radio, yRadius: radio)
        if let color { color.setStroke(); p.lineWidth = 1.25; p.stroke(); return }
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.saveGState()
        g.addPath(p.cgPath); g.setLineWidth(1); g.replacePathWithStrokedPath(); g.clip()
        let cs = [Tema.bordeAlto.cgColor, Tema.bordeBajo.cgColor] as CFArray
        if let d = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: cs, locations: [0, 1]) {
            g.drawLinearGradient(d, start: CGPoint(x: 0, y: c.minY), end: CGPoint(x: 0, y: c.maxY), options: [])
        }
        g.restoreGState()
    }
    static func pildora(_ r: NSRect, _ radio: CGFloat, apagada: Bool = false) {
        let p = NSBezierPath(roundedRect: r, xRadius: radio, yRadius: radio)
        if apagada { Tema.relleno.setFill(); p.fill(); return }
        let a = Tema.acento
        NSGradient(starting: a, ending: a.blended(withFraction: 0.14, of: .black) ?? a)?.draw(in: p, angle: NSGraphicsContext.current?.isFlipped == true ? 90 : -90)
        NSColor.white.withAlphaComponent(0.2).setStroke()
        let b = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: radio - 0.5, yRadius: radio - 0.5); b.lineWidth = 0.75; b.stroke()
    }
}

/// Fondo de la ventana. En pantalla es el cristal del sistema; en las capturas, un fondo inventado ya desenfocado.
final class Fondo: NSView {
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        if !Entorno.captura {
            let v = NSVisualEffectView(frame: bounds)
            v.material = .underWindowBackground; v.blendingMode = .behindWindow; v.state = .followsWindowActiveState
            v.autoresizingMask = [.width, .height]
            addSubview(v)
        }
        let velo = Velo(frame: bounds); velo.autoresizingMask = [.width, .height]
        addSubview(velo)
    }
    required init?(coder: NSCoder) { fatalError() }
    private final class Velo: NSView {
        override func draw(_ r: NSRect) {
            if Entorno.captura {
                let oscuro = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                NSGradient(colors: oscuro ? [NSColor(hex: 0x3A48C8), NSColor(hex: 0x8A3FA8), NSColor(hex: 0xD9744F)] : [NSColor(hex: 0x8FB8FF), NSColor(hex: 0xD9B6F5), NSColor(hex: 0xFFD2B0)])?.draw(in: bounds, angle: -35)
            }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency { NSColor.windowBackgroundColor.setFill() } else { Tema.velo.setFill() }
            bounds.fill(using: .sourceOver)
        }
    }
}

/// Botón de icono redondeado, con realce al pasar el ratón.
final class BotonIcono: NSButton {
    var activo = false { didSet { needsDisplay = true } }
    private var dentro = false { didSet { needsDisplay = true } }
    private let tam: CGFloat
    init(_ simbolo: String, _ ayuda: String, tam: CGFloat = 13, _ destino: AnyObject?, _ accion: Selector) {
        self.tam = tam
        super.init(frame: .zero)
        target = destino; action = accion
        isBordered = false; title = ""; toolTip = ayuda
        setAccessibilityLabel(ayuda)
        cambiar(simbolo)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: tam + 17).isActive = true
        heightAnchor.constraint(equalToConstant: tam + 15).isActive = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    func cambiar(_ s: String) {
        image = NSImage(systemSymbolName: s, accessibilityDescription: toolTip)?.withSymbolConfiguration(.init(pointSize: tam, weight: .semibold))
        needsDisplay = true
    }
    override func mouseEntered(with e: NSEvent) { dentro = true }
    override func mouseExited(with e: NSEvent) { dentro = false }
    override func draw(_ r: NSRect) {
        let zona = NSRect(x: bounds.midX - (tam + 17) / 2, y: bounds.midY - (tam + 13) / 2, width: tam + 17, height: tam + 13)
        if activo { Tarjeta.pildora(zona, zona.height / 2) }
        else if (dentro || isHighlighted), isEnabled {
            Tema.encima.setFill(); NSBezierPath(roundedRect: zona, xRadius: zona.height / 2, yRadius: zona.height / 2).fill()
        }
        let c = activo ? Tema.sobreAcento : (isEnabled ? Tema.texto : Tema.secundario.withAlphaComponent(0.4))
        guard let i = image?.withSymbolConfiguration(.init(paletteColors: [c])) else { return }
        let s = i.size
        i.draw(in: NSRect(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2, width: s.width, height: s.height), from: .zero, operation: .sourceOver, fraction: isHighlighted ? 0.6 : 1, respectFlipped: true, hints: nil)
    }
}

/// Grupo de botones dentro de una cápsula.
final class Capsula: NSStackView {
    init(_ v: [NSView], margen: CGFloat = 2) {
        super.init(frame: .zero)
        orientation = .horizontal; spacing = 1
        edgeInsets = NSEdgeInsets(top: margen, left: margen, bottom: margen, right: margen)
        v.forEach { addArrangedSubview($0) }
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ r: NSRect) {
        Tema.relleno.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        Tarjeta.borde(bounds.insetBy(dx: 0.5, dy: 0.5), bounds.height / 2 - 0.5)
    }
}

func etiqueta(_ s: String = "", _ f: NSFont, _ c: NSColor = Tema.texto) -> NSTextField {
    let t = NSTextField(labelWithString: s)
    t.font = f; t.textColor = c; t.lineBreakMode = .byTruncatingMiddle
    t.cell?.usesSingleLineMode = true
    t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    t.translatesAutoresizingMaskIntoConstraints = false
    return t
}

extension NSView {
    func llenar(_ p: NSView, _ i: NSEdgeInsets = .init()) {
        translatesAutoresizingMaskIntoConstraints = false
        p.addSubview(self)
        NSLayoutConstraint.activate([leadingAnchor.constraint(equalTo: p.leadingAnchor, constant: i.left), trailingAnchor.constraint(equalTo: p.trailingAnchor, constant: -i.right),
                                     topAnchor.constraint(equalTo: p.topAnchor, constant: i.top), bottomAnchor.constraint(equalTo: p.bottomAnchor, constant: -i.bottom)])
    }
}

/// Puntos de color de las etiquetas.
final class Puntos: NSView {
    var colores: [NSColor] = [] { didSet { isHidden = colores.isEmpty; invalidateIntrinsicContentSize(); needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: colores.isEmpty ? 0 : 8 + CGFloat(colores.count - 1) * 5, height: 8) }
    override func draw(_ r: NSRect) {
        for (i, c) in colores.enumerated() {
            let o = NSBezierPath(ovalIn: NSRect(x: CGFloat(i) * 5, y: bounds.midY - 4, width: 8, height: 8))
            c.setFill(); o.fill()
        }
    }
}

// MARK: Piezas en SwiftUI (hojas, ajustes e información)

extension Color {
    static var acento: Color { Color(nsColor: Tema.acento) }
    static var sobreAcento: Color { Color(nsColor: Tema.sobreAcento) }
    static var tinta: Color { Color(nsColor: Tema.texto) }
    static var suave: Color { Color(nsColor: Tema.secundario) }
}

struct BotonPildora: View {
    let titulo: String
    var principal = false
    var activo = true
    let accion: () -> Void
    var body: some View {
        Button(action: accion) {
            Text(titulo).font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(principal ? Color.sobreAcento : .tinta)
                .padding(.horizontal, 15).frame(height: 30)
                .background(Capsule().fill(principal ? AnyShapeStyle(LinearGradient(colors: [.acento, .acento.opacity(0.86)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color(nsColor: Tema.relleno))))
                .overlay(Capsule().strokeBorder(Color(nsColor: Tema.bordeAlto).opacity(0.7), lineWidth: 0.75))
                .contentShape(Capsule())
        }.buttonStyle(.plain).opacity(activo ? 1 : 0.4).disabled(!activo)
    }
}

struct SelectorCapsula<T: Hashable>: View {
    let opciones: [(T, String)]
    @Binding var valor: T
    var body: some View {
        HStack(spacing: 2) {
            ForEach(opciones, id: \.0) { v, t in
                Button { valor = v } label: {
                    Text(t).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(v == valor ? Color.sobreAcento : .suave)
                        .padding(.horizontal, 13).frame(height: 26)
                        .background { if v == valor { Capsule().fill(Color.acento) } }.contentShape(Capsule())
                }.buttonStyle(.plain)
            }
        }.padding(2).background(Capsule().fill(Color(nsColor: Tema.relleno)))
    }
}

struct Campo: View {
    let titulo: String
    @Binding var texto: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !titulo.isEmpty { Text(titulo).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(Color.suave) }
            TextField("", text: $texto).textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Color.tinta)
                .padding(.horizontal, 10).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(nsColor: Tema.relleno)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color(nsColor: Tema.linea), lineWidth: 1))
                .accessibilityLabel(titulo)
        }
    }
}

struct FondoHoja: View {
    var body: some View { Color(nsColor: .par(NSColor(hex: 0xF3F4F8), NSColor(hex: 0x1B1B22))) }
}
