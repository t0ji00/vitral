import AppKit
import Nucleo
import SwiftUI

/// Capa modal dentro de la propia ventana: oscurece el fondo y centra una tarjeta.
final class CapaModal: NSView {
    private let cerrar: () -> Void
    init<V: View>(_ v: V, cerrar: @escaping () -> Void) {
        self.cerrar = cerrar
        super.init(frame: .zero)
        let h = NSHostingView(rootView: v.background(FondoHoja()).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color(nsColor: Tema.bordeAlto).opacity(0.7), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.35), radius: 30, y: 14))
        h.translatesAutoresizingMaskIntoConstraints = false
        addSubview(h)
        NSLayoutConstraint.activate([h.centerXAnchor.constraint(equalTo: centerXAnchor), h.centerYAnchor.constraint(equalTo: centerYAnchor)])
        setAccessibilityModal(true)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ r: NSRect) { NSColor.black.withAlphaComponent(0.34).setFill(); bounds.fill(using: .sourceOver) }
    override func mouseDown(with e: NSEvent) {}
    override func rightMouseDown(with e: NSEvent) {}
    override func scrollWheel(with e: NSEvent) {}
    override var acceptsFirstResponder: Bool { true }
    override func cancelOperation(_ s: Any?) { cerrar() }
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { cerrar() } }
}

/// Estado de la hoja de renombrar. Es un objeto y no @State: las Command Line Tools no traen las macros de SwiftUI.
final class ModeloLote: ObservableObject {
    let elementos: [(url: URL, esCarpeta: Bool)]
    @Published var regla: Regla { didSet { if regla != oldValue { previas = Lote.previa(elementos, regla: regla) } } }
    @Published var desde: String { didSet { regla.desde = max(0, min(999_999, Int(desde) ?? 1)) } }
    @Published private(set) var previas: [Previa]
    init(_ e: [(url: URL, esCarpeta: Bool)], _ r: Regla) { elementos = e; regla = r; desde = String(r.desde); previas = Lote.previa(e, regla: r) }
}

struct HojaRenombrar: View {
    @ObservedObject var m: ModeloLote
    let hacer: ([(URL, String)]) -> Void
    let cancelar: () -> Void

    var body: some View {
        let previas = m.previas, mal = previas.filter { $0.problema != nil }.count, cambian = previas.filter(\.cambia).count
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("Renombrar \(Formato.plural(m.elementos.count, "elemento", "elementos"))").font(.system(size: 19, weight: .bold, design: .rounded)).foregroundStyle(Color.tinta)
                Spacer()
                SelectorCapsula(opciones: [(Regla.Modo.reemplazar, "Reemplazar"), (.anadir, "Añadir"), (.formato, "Numerar")], valor: $m.regla.modo)
            }
            HStack(alignment: .bottom, spacing: 12) {
                switch m.regla.modo {
                case .reemplazar:
                    Campo(titulo: "Buscar", texto: $m.regla.buscar); Campo(titulo: "Cambiar por", texto: $m.regla.poner)
                case .anadir:
                    Campo(titulo: "Texto", texto: $m.regla.texto)
                    SelectorCapsula(opciones: [(false, "Antes"), (true, "Después")], valor: $m.regla.alFinal)
                case .formato:
                    Campo(titulo: "Nombre", texto: $m.regla.base)
                    Campo(titulo: "Empezar en", texto: $m.desde).frame(width: 90)
                    SelectorCapsula(opciones: [(1, "1"), (2, "01"), (3, "001"), (4, "0001")], valor: $m.regla.cifras)
                }
            }
            VStack(spacing: 0) {
                HStack { Text("AHORA").frame(maxWidth: .infinity, alignment: .leading); Text("QUEDARÁ").frame(maxWidth: .infinity, alignment: .leading) }
                    .font(.system(size: 10, weight: .bold, design: .rounded)).kerning(0.6).foregroundStyle(Color.suave).padding(.horizontal, 14).padding(.vertical, 8)
                Rectangle().fill(Color(nsColor: Tema.linea)).frame(height: 1)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(previas) { p in
                            HStack(spacing: 8) {
                                Text(p.antes).foregroundStyle(Color.suave).frame(maxWidth: .infinity, alignment: .leading)
                                HStack(spacing: 6) {
                                    Text(p.despues).foregroundStyle(p.problema != nil ? Color.red : (p.cambia ? Color.tinta : .suave)).fontWeight(p.cambia ? .semibold : .regular)
                                    if let x = p.problema {
                                        Text(x).font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Color(nsColor: NSColor(hex: 0xC93A2E)))).fixedSize()
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .font(.system(size: 12.5)).lineLimit(1).truncationMode(.middle).padding(.horizontal, 14).frame(height: 27)
                        }
                    }.padding(.vertical, 4)
                }.frame(height: 226)
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: Tema.tarjeta)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(nsColor: Tema.linea), lineWidth: 1))
            HStack(spacing: 10) {
                Text(mal > 0 ? "\(Formato.plural(mal, "nombre no vale", "nombres no valen")): corrígelo para continuar." : "Cambian \(cambian) de \(m.elementos.count). La extensión se conserva.")
                    .font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(mal > 0 ? Color.red : .suave)
                Spacer()
                BotonPildora(titulo: "Cancelar", accion: cancelar).keyboardShortcut(.cancelAction)
                BotonPildora(titulo: "Renombrar", principal: true, activo: mal == 0 && cambian > 0) { hacer(previas.map { ($0.url, $0.despues) }) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 640)
    }
}

struct Interruptor: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { withAnimation(.snappy(duration: 0.18)) { c.isOn.toggle() } } label: {
            Capsule().fill(c.isOn ? Color.acento : Color(nsColor: .par(NSColor(hex: 0xC9CAD3), NSColor(hex: 0x4A4B57)))).frame(width: 38, height: 22)
                .overlay(alignment: c.isOn ? .trailing : .leading) { Circle().fill(.white).padding(2.5) }
        }.buttonStyle(.plain).accessibilityAddTraits(c.isOn ? .isSelected : [])
    }
}

struct HojaAjustes: View {
    @ObservedObject var a = Ajustes.yo
    @ObservedObject var pre = Predeterminada.yo
    /// Alto máximo: si no cabe, las opciones se desplazan y «Listo» sigue a la vista.
    let alto: CGFloat
    let cerrar: () -> Void
    private func fila<C: View>(_ t: String, _ d: String = "", @ViewBuilder _ c: () -> C) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(t).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.tinta)
                if !d.isEmpty { Text(d).font(.system(size: 11)).foregroundStyle(Color.suave).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(); c()
        }.padding(.horizontal, 14).padding(.vertical, 9)
    }
    private func interruptor(_ t: String, _ b: Binding<Bool>) -> some View {
        fila(t) { Toggle(t, isOn: b).labelsHidden().toggleStyle(Interruptor()) }
    }
    private func tarjeta<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t.uppercased()).font(.system(size: 10, weight: .bold, design: .rounded)).kerning(0.6).foregroundStyle(Color.suave).padding(.leading, 6)
            VStack(spacing: 0) { c() }.background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(nsColor: Tema.tarjeta)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color(nsColor: Tema.linea), lineWidth: 1))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Ajustes").font(.system(size: 19, weight: .bold, design: .rounded)).foregroundStyle(Color.tinta)
            ViewThatFits(in: .vertical) { opciones; ScrollView { opciones.padding(.trailing, 10) } }
            HStack { Spacer(); BotonPildora(titulo: "Listo", principal: true, accion: cerrar).keyboardShortcut(.defaultAction) }
        }.padding(22).frame(width: 520).frame(maxHeight: alto)
    }
    private var opciones: some View {
        VStack(alignment: .leading, spacing: 16) {
            tarjeta("Apariencia") {
                fila("Tema") { SelectorCapsula(opciones: Apariencia.allCases.map { ($0, $0.titulo) }, valor: $a.apariencia) }
                fila("Color de acento") {
                    HStack(spacing: 7) {
                        ForEach(Tema.acentos, id: \.1) { n, c in
                            Button { a.acento = c } label: {
                                Circle().fill(Color(nsColor: NSColor(hex: c))).frame(width: 20, height: 20)
                                    .overlay { if a.acento == c { Circle().strokeBorder(Color.tinta, lineWidth: 2) } }
                            }.buttonStyle(.plain).help(n).accessibilityLabel(n)
                        }
                    }
                }
            }
            tarjeta("Abrir carpetas") {
                fila("Usar \(Entorno.nombre) para abrir carpetas", pre.ocupada ? "Si macOS te pregunta, elige la app que quieras usar." : !pre.problema.isEmpty ? pre.problema : (pre.carpetas ? "Carpetas, discos y «Mostrar en Finder» de las demás apps se abren aquí." : "«Mostrar en Finder» y los discos de las demás apps se abren aquí. Si una app abre una carpeta sin más, macOS solo deja usar Finder.") + " Las apps ya abiertas lo notan al reiniciarlas.") {
                    Toggle("Usar \(Entorno.nombre) para abrir carpetas", isOn: Binding(get: { pre.activa }, set: { pre.cambiar($0) })).labelsHidden().toggleStyle(Interruptor()).disabled(pre.ocupada)
                }.fixedSize(horizontal: false, vertical: true)
            }
            tarjeta("Archivos") {
                fila("Color de las carpetas") { SelectorCapsula(opciones: [(false, "El de tu Mac"), (true, "Acento")], valor: $a.carpetasAcento) }
                interruptor("Carpetas primero", $a.carpetasPrimero)
                interruptor("Mostrar archivos ocultos", $a.ocultos)
                fila("Tamaño de los iconos") { Slider(value: $a.icono, in: 48...144, step: 8).frame(width: 180).tint(.acento) }
            }
            tarjeta("Barra lateral") {
                interruptor("Favoritos", $a.verFavoritos); interruptor("Discos", $a.verDiscos); interruptor("Etiquetas", $a.verEtiquetas)
            }
        }
    }
}

/// Panel de información de lo seleccionado.
final class ModeloInfo: ObservableObject {
    @Published var elementos: [Elemento] = []
    /// Dimensiones, páginas o duración: los da quien lee el contenido.
    @Published var detalles: [Dato] = []
    @Published var peso: String?
    private var gen = 0
    private var espera: DispatchWorkItem?

    func poner(_ e: [Elemento]) {
        if e.map(\.url) == elementos.map(\.url), e.map(\.modificado) == elementos.map(\.modificado), e.map(\.tamano) == elementos.map(\.tamano), e.map(\.soloNube) == elementos.map(\.soloNube), e.map(\.etiquetas) == elementos.map(\.etiquetas) { return }
        let otro = e.map(\.url) != elementos.map(\.url) || e.map(\.modificado) != elementos.map(\.modificado)
        elementos = e
        gen += 1
        espera?.cancel()
        if otro { peso = nil; detalles = [] }
        guard !e.isEmpty else { return }
        let g = gen
        // Se espera un poco para no calcular nada mientras se recorre la lista con las flechas.
        let w = DispatchWorkItem { [weak self] in
            DispatchQueue.global(qos: .utility).async {
                var b: Int64 = 0
                for x in e.prefix(2000) { b += Listado.tamanoTotal(x.url, seguir: { self?.gen == g }).bytes }
                var d: [Dato] = []
                if e.count == 1, e[0].esCarpeta, let n = try? Listado.leer(e[0].url, ocultos: false).count { d = [Dato("Contiene", Formato.plural(n, "elemento", "elementos"))] }
                if e.count > 1 { d = Self.resumen(e) }
                DispatchQueue.main.async { if let self, self.gen == g { self.peso = Formato.bytes(b); if !d.isEmpty { self.detalles = d } } }
            }
        }
        espera = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }
    /// «3 de Imagen PNG, 1 de Carpeta», de más a menos.
    static func resumen(_ e: [Elemento]) -> [Dato] {
        var cuenta: [String: Int] = [:]
        for x in e.prefix(2000) { cuenta[x.tipo, default: 0] += 1 }
        let orden: [String] = cuenta.keys.sorted { (a: String, b: String) -> Bool in cuenta[a]! == cuenta[b]! ? a < b : cuenta[a]! > cuenta[b]! }
        var d: [Dato] = orden.prefix(4).map { Dato($0, String(cuenta[$0]!)) }
        if orden.count > 4 { var n = 0; for t in orden.dropFirst(4) { n += cuenta[t]! }; d.append(Dato("Otros tipos", String(n))) }
        let f: [Date] = e.map(\.modificado)
        if let a = f.min(), let b = f.max() { let x = Formato.fecha(a), y = Formato.fecha(b); d.append(Dato("Modificados", x == y ? x : x + " – " + y)) }
        return d
    }
}

struct VistaInfo: View {
    @ObservedObject var m: ModeloInfo
    @ObservedObject var a = Ajustes.yo
    private func dato(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(t).font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(Color.suave)
            Text(v).font(.system(size: 12.5)).foregroundStyle(Color.tinta).textSelection(.enabled).lineLimit(3)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let e = m.elementos.first {
                    Text(m.elementos.count == 1 ? e.visible : Formato.plural(m.elementos.count, "elemento", "elementos"))
                        .font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(Color.tinta).lineLimit(3)
                    if m.elementos.count == 1 { dato("Tipo", e.tipo) }
                    dato("Tamaño", m.peso ?? "Calculando…")
                    ForEach(m.detalles, id: \.self) { dato($0.titulo, $0.valor) }
                    if m.elementos.count == 1 {
                        dato("Modificado", Formato.fecha(e.modificado))
                        dato("Creado", Formato.fecha(e.creado))
                        if !e.etiquetas.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Etiquetas").font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(Color.suave)
                                ForEach(e.etiquetas, id: \.self) { t in
                                    HStack(spacing: 6) { Circle().fill(Color(nsColor: Entorno.colorEtiqueta(t))).frame(width: 9, height: 9); Text(t).font(.system(size: 12.5)).foregroundStyle(Color.tinta) }
                                }
                            }
                        }
                        dato("Ubicación", Formato.ruta(e.url.deletingLastPathComponent()))
                    }
                } else {
                    Text("Selecciona un archivo para verlo aquí.").font(.system(size: 12.5, design: .rounded)).foregroundStyle(Color.suave)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 60)
                }
            }.padding(16)
        }
    }
}
