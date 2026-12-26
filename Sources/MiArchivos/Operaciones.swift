import AppKit
import Nucleo
import SwiftUI

/// Operaciones en curso, compartidas por todas las ventanas.
final class Operaciones: ObservableObject {
    static let yo = Operaciones()
    final class Curso: ObservableObject, Identifiable {
        let titulo: String
        let trabajo = Trabajo()
        @Published var p = Trabajo.Progreso()
        @Published var visible = false
        @Published var cancelando = false
        init(_ t: String) { titulo = t }
    }
    @Published private(set) var cursos: [Curso] = []
    let historial = Historial()
    /// Aviso pasajero con el resultado de una operación.
    @Published private(set) var aviso: (titulo: String, texto: String)?
    private var quitar: DispatchWorkItem?
    func avisar(_ t: String, _ d: String) {
        aviso = (t, d)
        quitar?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.aviso = nil }
        quitar = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 9, execute: w)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: "\(t). \(d)", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
    func cerrarAviso() { quitar?.cancel(); aviso = nil }

    /// Ejecuta fuera del hilo principal; `fin` llega al principal. La tarjeta solo aparece si tarda.
    @discardableResult
    func lanzar(_ titulo: String, _ f: @escaping (Trabajo) -> Resultado, fin: @escaping (Resultado) -> Void) -> Curso {
        let c = Curso(titulo)
        c.trabajo.alProgresar = { p in DispatchQueue.main.async { c.p = p } }
        cursos.append(c)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { c.visible = true; self.objectWillChange.send() }
        // Mantiene el Mac despierto y evita que el sistema cierre la app a mitad.
        let act = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .suddenTerminationDisabled, .automaticTerminationDisabled], reason: titulo)
        DispatchQueue.global(qos: .userInitiated).async {
            let r = f(c.trabajo)
            DispatchQueue.main.async {
                ProcessInfo.processInfo.endActivity(act)
                self.cursos.removeAll { $0 === c }
                fin(r)
            }
        }
        return c
    }
    func simular(_ titulo: String, _ p: Trabajo.Progreso) { let c = Curso(titulo); c.p = p; c.visible = true; cursos = [c] }
}

struct BandejaOperaciones: View {
    @ObservedObject var o = Operaciones.yo
    var body: some View {
        VStack(spacing: 8) { 
            if let a = o.aviso {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(Color.acento)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.titulo).font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Color.tinta)
                        Text(a.texto).font(.system(size: 11.5)).foregroundStyle(Color.suave).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button { o.cerrarAviso() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.tinta).frame(width: 26, height: 26).background(Circle().fill(Color(nsColor: Tema.relleno))) }
                        .buttonStyle(.plain).accessibilityLabel("Cerrar aviso")
                }.modifier(TarjetaFlotante())
            }
            ForEach(o.cursos.filter(\.visible)) { FilaCurso(c: $0) }
        }
    }
    private struct FilaCurso: View {
        @ObservedObject var c: Operaciones.Curso
        var body: some View {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(c.cancelando ? "Cancelando…" : c.titulo).font(.system(size: 12.5, weight: .semibold, design: .rounded)).foregroundStyle(Color.tinta)
                        Spacer()
                        Text(c.p.total > 0 ? "\(Int(c.p.fraccion * 100)) %" : "").font(.system(size: 11.5, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(Color.suave)
                    }
                    GeometryReader { g in
                        Capsule().fill(Color(nsColor: Tema.relleno))
                        Capsule().fill(Color.acento).frame(width: max(5, g.size.width * c.p.fraccion))
                    }.frame(height: 5)
                    Text(c.p.actual.isEmpty ? "Preparando…" : c.p.actual).font(.system(size: 11)).foregroundStyle(Color.suave).lineLimit(1).truncationMode(.middle)
                }
                Button { c.cancelando = true; c.trabajo.cancelar() } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.tinta).frame(width: 26, height: 26).background(Circle().fill(Color(nsColor: Tema.relleno)))
                }.buttonStyle(.plain).help("Cancelar").accessibilityLabel("Cancelar")
            }
            .modifier(TarjetaFlotante())
        }
    }
}

struct TarjetaFlotante: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 15).padding(.vertical, 11).frame(width: 330)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(nsColor: .par(NSColor(hex: 0xFBFBFE), NSColor(hex: 0x26262F)))).shadow(color: .black.opacity(0.28), radius: 14, y: 6))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color(nsColor: Tema.bordeAlto).opacity(0.7), lineWidth: 0.75))
    }
}
