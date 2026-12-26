import AppKit
import Nucleo
import SwiftUI

/// Copias abiertas de una app, incluidos los ayudantes que lleva dentro. Solo se piden cierres normales.
enum AppsAbiertas {
    static func de(_ u: URL) -> [NSRunningApplication] {
        let p = Vigilante.real(u.path)
        return NSWorkspace.shared.runningApplications.filter { a in
            guard !a.isTerminated, let b = a.bundleURL.map({ Vigilante.real($0.path) }) else { return false }
            return b == p || b.hasPrefix(p + "/")
        }
    }
    static var espera = 20.0
    static func cerrar(_ u: URL, _ fin: @escaping (Bool) -> Void) {
        de(u).forEach { $0.terminate() }
        let tope = Date().addingTimeInterval(espera)
        func mirar() { if de(u).isEmpty { fin(true) } else if Date() > tope { fin(false) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: mirar) } }
        mirar()
    }
}

final class SeccionApps: SeccionTabla {
    private struct Fila { let a: AppInstalada; let e: Elemento; var tamano: Int64? }
    private var todas: [Fila] = [], filas: [Fila] = [], gen = 0
    private var bQuitar: BotonTexto!

    init(_ v: Ventana) {
        super.init(.aplicaciones, v, columnas: [("nombre", "Nombre", 260, false), ("version", "Versión", 100, false), ("uso", "Último uso", 142, false), ("origen", "Origen", 100, false), ("tamano", "Tamaño", 90, true)], orden: ("nombre", true))
        tabla.allowsMultipleSelection = false
        bQuitar = BotonTexto("Desinstalar…", activo: false) { [weak self] in self?.desinstalar() }
        let m = NSView(); m.setContentHuggingPriority(.init(1), for: .horizontal)
        botones.addArrangedSubview(bQuitar); botones.addArrangedSubview(m)
        cambioSeleccion()
    }
    required init?(coder: NSCoder) { fatalError() }

    var nombres: [String] { filas.map(\.a.nombre) }
    private var elegida: Fila? { filas.indices.contains(tabla.selectedRow) ? filas[tabla.selectedRow] : nil }
    override var paraVer: [Elemento] { elegida.map { [$0.e] } ?? [] }
    func seleccionar(_ n: String) { if let i = filas.firstIndex(where: { $0.a.nombre == n }) { tabla.selectRowIndexes([i], byExtendingSelection: false) } }
    func desinstalar() { if let f = elegida { ventana?.desinstalar(f.a.url) } }

    override func recargar() {
        gen += 1
        let g = gen
        if todas.isEmpty { avisar("Buscando apps…") }
        DispatchQueue.global(qos: .userInitiated).async {
            let l = Entorno.desinstalador.instaladas().map { Fila(a: $0, e: Elemento(url: $0.url), tamano: Self.deSpotlight($0.url)) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.gen == g else { return }
                self.todas = l; self.rehacer()
            }
            // Las que Spotlight no tiene pesadas se cuentan aquí.
            for f in l where f.tamano == nil {
                let b = Listado.tamanoTotal(f.a.url, seguir: { [weak self] in self?.gen == g }).bytes
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.gen == g else { return }
                    if let i = self.todas.firstIndex(where: { $0.a == f.a }) { self.todas[i].tamano = b }
                    if let i = self.filas.firstIndex(where: { $0.a == f.a }) { self.filas[i].tamano = b; self.tabla.reloadData(forRowIndexes: [i], columnIndexes: IndexSet(0..<self.tabla.numberOfColumns)) }
                }
            }
        }
    }
    /// Una app de menos de 1 MB es casi siempre un dato de Spotlight sin poner al día: se cuenta de verdad.
    private static func deSpotlight(_ u: URL) -> Int64? { (Entorno.ficha(u, kMDItemFSSize) as? NSNumber)?.int64Value.fiable }
    override func parar() { gen += 1 }
    override func rehacer() {
        let antes = elegida?.a
        filas = (texto.isEmpty ? todas : todas.filter { Self.coincide($0.a.nombre, texto) }).sorted { a, b in
            let n = a.a.nombre.localizedStandardCompare(b.a.nombre)
            func c<T: Comparable>(_ x: T, _ y: T) -> ComparisonResult { x == y ? .orderedSame : x < y ? .orderedAscending : .orderedDescending }
            let r: ComparisonResult
            switch orden.id {
            case "version": r = a.a.version.compare(b.a.version, options: .numeric)
            case "uso": r = c(a.a.ultimoUso ?? .distantPast, b.a.ultimoUso ?? .distantPast)
            case "origen": r = c(a.a.procedencia, b.a.procedencia)
            case "tamano": r = c(a.tamano ?? -1, b.tamano ?? -1)
            default: r = n
            }
            if r == .orderedSame { return n == .orderedSame ? a.a.url.path < b.a.url.path : n == .orderedAscending }
            return (r == .orderedAscending) == orden.asc
        }
        tabla.reloadData()
        if let i = filas.firstIndex(where: { $0.a == antes }) { tabla.selectRowIndexes([i], byExtendingSelection: false) }
        avisar(filas.isEmpty ? (texto.isEmpty ? "No hay apps" : "Nada coincide con «\(texto)»") : nil)
        cambioSeleccion()
    }
    override func cambioSeleccion() {
        guard bQuitar != nil else { return }
        bQuitar.isEnabled = elegida.map { $0.a.bloqueo == nil } ?? false
        estado.stringValue = elegida.map { f in f.a.bloqueo.map { "\(f.a.nombre): \($0)" } ?? Formato.ruta(f.a.url) } ?? Formato.plural(filas.count, "app", "apps")
    }
    override func doble() { if tabla.clickedRow >= 0, elegida?.a.bloqueo == nil { desinstalar() } }
    override func menuFilas() -> NSMenu? {
        guard let f = elegida else { return nil }
        let m = NSMenu()
        if f.a.bloqueo == nil { m.addItem(MenuCierre("Desinstalar…") { [weak self] in self?.desinstalar() }) } else {
            let i = NSMenuItem(title: "No se puede desinstalar desde aquí", action: nil, keyEquivalent: ""); i.isEnabled = false; i.toolTip = f.a.bloqueo; m.addItem(i)
        }
        m.addItem(.separator())
        m.addItem(MenuCierre("Mostrar en su carpeta") { [weak self] in self?.ventana?.cerrarSeccion(); self?.ventana?.activo.mostrarEnPestana(f.a.url.deletingLastPathComponent(), marcar: [f.a.url]) })
        return m
    }
    override func numberOfRows(in t: NSTableView) -> Int { filas.count }
    override func tableView(_ t: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        guard let id = c?.identifier.rawValue, id != "margen", filas.indices.contains(row) else { return nil }
        let v = celda(id), f = filas[row]
        v.alphaValue = f.a.bloqueo == nil ? 1 : 0.5
        if let n = v as? CeldaNombre { n.poner(f.e, conFlecha: false); n.nombre.stringValue = f.a.nombre; n.toolTip = f.a.bloqueo; return n }
        let s = (v as! CeldaTexto).texto
        switch id {
        case "version": s.stringValue = f.a.version
        case "uso": s.stringValue = f.a.ultimoUso.map(Formato.fecha) ?? "—"
        case "origen": s.stringValue = f.a.bloqueo == "Es parte de macOS." ? "macOS" : f.a.procedencia.isEmpty ? "—" : f.a.procedencia
        default: s.stringValue = f.tamano.map { $0 > 0 ? Formato.bytes($0) : "—" } ?? "—"
        }
        return v
    }
}

final class ModeloDesinstalar: ObservableObject {
    let app: AppInstalada, peso: Int64, restos: [Resto], icono: NSImage
    @Published var marcados: Set<URL>
    init(_ a: AppInstalada, _ p: Int64, _ r: [Resto]) {
        app = a; peso = p; restos = r; icono = NSWorkspace.shared.icon(forFile: a.url.path)
        marcados = Set(r.filter(\.segura).map(\.url))
    }
    var elegidos: [Resto] { restos.filter { marcados.contains($0.url) } }
    var total: String {
        let e = elegidos, b = Formato.bytes(peso + e.reduce(0) { $0 + ($1.tamano ?? 0) })
        return "\(Formato.plural(1 + e.count, "elemento", "elementos")) · \(e.contains { $0.tamano == nil } ? "al menos " : "")\(b)"
    }
}

/// Lista completa de lo que se va a mover a la Papelera al desinstalar una app.
struct HojaDesinstalar: View {
    @ObservedObject var m: ModeloDesinstalar
    let alto: CGFloat
    let hacer: ([Resto]) -> Void
    let cancelar: () -> Void
    private func nota(_ s: String, _ i: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: i).font(.system(size: 11, weight: .bold)).foregroundStyle(Color(nsColor: NSColor(hex: 0xF0904C)))
            Text(s).font(.system(size: 12)).foregroundStyle(Color.tinta).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func peso(_ b: Int64?) -> some View { Text(b.map(Formato.bytes) ?? "—").font(.system(size: 12).monospacedDigit()).foregroundStyle(Color.suave).help(b == nil ? "macOS protege esta carpeta y no se mira dentro." : "") }
    private func fila(_ r: Resto) -> some View {
        let si = m.marcados.contains(r.url)
        return Button { if si { m.marcados.remove(r.url) } else { m.marcados.insert(r.url) } } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: si ? "checkmark.square.fill" : "square").font(.system(size: 16, weight: .medium)).foregroundStyle(si ? Color.acento : .suave)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.clase).font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Color.tinta)
                    Text(Formato.ruta(r.url)).font(.system(size: 11.5)).foregroundStyle(Color.suave).lineLimit(1).truncationMode(.middle).help(r.url.path)
                    if !r.segura { Text(r.motivo).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color(nsColor: .par(NSColor(hex: 0x9A4A0C), NSColor(hex: 0xF5B07C)))).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 8)
                peso(r.tamano)
            }.padding(.horizontal, 14).padding(.vertical, 8).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(r.clase), \(r.url.lastPathComponent). \(r.motivo)").accessibilityAddTraits(si ? .isSelected : [])
    }
    private func titulo(_ s: String) -> some View {
        Text(s.uppercased()).font(.system(size: 10, weight: .bold, design: .rounded)).kerning(0.6).foregroundStyle(Color.suave).padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 3).frame(maxWidth: .infinity, alignment: .leading)
    }
    var body: some View {
        let seguros = m.restos.filter(\.segura), dudosos = m.restos.filter { !$0.segura }
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: m.icono).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Desinstalar «\(m.app.nombre)»").font(.system(size: 19, weight: .bold, design: .rounded)).foregroundStyle(Color.tinta).lineLimit(1).truncationMode(.middle)
                    Text([m.app.version.isEmpty ? nil : "Versión \(m.app.version)", Formato.bytes(m.peso), m.app.ultimoUso.map { "Último uso: \(Formato.fecha($0))" }].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(Color.suave)
                }
            }
            if !m.app.avisos.isEmpty { VStack(spacing: 7) { ForEach(m.app.avisos, id: \.self) { nota($0, "info.circle.fill") } } }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    titulo("App")
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "checkmark.square.fill").font(.system(size: 16, weight: .medium)).foregroundStyle(Color.suave)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.app.url.lastPathComponent).font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Color.tinta)
                            Text(Formato.ruta(m.app.url)).font(.system(size: 11.5)).foregroundStyle(Color.suave).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer(minLength: 8); peso(m.peso)
                    }.padding(.horizontal, 14).padding(.vertical, 8)
                    if !seguros.isEmpty { titulo("Archivos de esta app"); ForEach(seguros, id: \.self) { fila($0) } }
                    if !dudosos.isEmpty { titulo("Podrían ser de otra app: revísalos"); ForEach(dudosos, id: \.self) { fila($0) } }
                    if m.restos.isEmpty { Text("No se encontraron más archivos suyos.").font(.system(size: 12)).foregroundStyle(Color.suave).padding(14) }
                }.padding(.bottom, 6)
            }
            .frame(minHeight: 120, maxHeight: 340)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: Tema.tarjeta)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(nsColor: Tema.linea), lineWidth: 1))
            if !m.elegidos.isEmpty { nota("Los datos de una app pueden incluir documentos, cuentas o partidas guardadas. Desmarca lo que quieras conservar.", "exclamationmark.triangle.fill") }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(m.total).font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Color.tinta)
                    Text("Todo va a la Papelera y se puede deshacer.").font(.system(size: 11.5)).foregroundStyle(Color.suave)
                }
                Spacer()
                BotonPildora(titulo: "Cancelar", accion: cancelar).keyboardShortcut(.cancelAction)
                BotonPildora(titulo: "Mover a la Papelera", principal: true) { hacer(m.elegidos) }
            }
        }.padding(22).frame(width: 620).frame(maxHeight: alto)
    }
}

private extension Int64 { var fiable: Int64? { self >= 1_000_000 ? self : nil } }
