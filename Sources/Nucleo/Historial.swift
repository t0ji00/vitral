import Foundation

/// Pilas de deshacer y rehacer. Se usa desde el hilo principal.
public final class Historial {
    public struct Entrada {
        public let nombre: String
        public var pasos: [Paso]
    }
    public private(set) var hechas: [Entrada] = []
    public private(set) var deshechas: [Entrada] = []
    public init() {}

    public func anotar(_ nombre: String, _ pasos: [Paso]) {
        guard !pasos.isEmpty else { return }
        hechas.append(Entrada(nombre: nombre, pasos: pasos))
        if hechas.count > 100 { hechas.removeFirst() }
        deshechas.removeAll()
    }
    public func sacar(rehacer: Bool) -> Entrada? { rehacer ? deshechas.popLast() : hechas.popLast() }
    /// Guarda el resultado de deshacer (o rehacer) una entrada.
    public func cerrar(_ e: Entrada, _ v: Motor.Vuelta, rehacer: Bool) {
        let inversa = Entrada(nombre: e.nombre, pasos: v.inversos), resto = Entrada(nombre: e.nombre, pasos: v.pendientes)
        if rehacer {
            if !inversa.pasos.isEmpty { hechas.append(inversa) }
            if !resto.pasos.isEmpty { deshechas.append(resto) }
        } else {
            if !inversa.pasos.isEmpty { deshechas.append(inversa) }
            if !resto.pasos.isEmpty { hechas.append(resto) }
        }
    }
}
