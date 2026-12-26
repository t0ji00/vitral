import Foundation

/// Regla para renombrar varios elementos. Actúa sobre el nombre; la extensión se conserva.
public struct Regla: Equatable {
    public enum Modo: String, CaseIterable { case reemplazar, anadir, formato }
    public var modo: Modo = .reemplazar
    public var buscar = ""
    public var poner = ""
    public var texto = ""
    public var alFinal = true
    public var base = "Archivo"
    public var desde = 1
    public var cifras = 2
    public init() {}

    public func aplicar(_ nombre: String, esCarpeta: Bool, indice: Int) -> String {
        let ns = nombre as NSString
        let ext = esCarpeta || ns.deletingPathExtension.isEmpty ? "" : ns.pathExtension
        let raiz = ext.isEmpty ? nombre : ns.deletingPathExtension
        var n = raiz
        switch modo {
        case .reemplazar: if !buscar.isEmpty { n = raiz.replacingOccurrences(of: buscar, with: poner, options: [.caseInsensitive]) }
        case .anadir: n = alFinal ? raiz + texto : texto + raiz
        case .formato:
            let num = String(desde + indice)
            n = base + (base.isEmpty ? "" : " ") + String(repeating: "0", count: max(0, cifras - num.count)) + num
        }
        return ext.isEmpty ? n : n + "." + ext
    }
}

public struct Previa: Identifiable {
    public let id: Int
    public let url: URL
    public let antes: String
    public let despues: String
    public let problema: String?
    public var cambia: Bool { antes != despues }
}

public enum Lote {
    /// Calcula cómo quedarían los nombres y marca los que chocan entre sí o con otros de la carpeta.
    public static func previa(_ elementos: [(url: URL, esCarpeta: Bool)], regla: Regla) -> [Previa] {
        func clave(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
        let nuevos = elementos.enumerated().map { regla.aplicar($1.url.lastPathComponent, esCarpeta: $1.esCarpeta, indice: $0) }
        var ocupados: [String: Set<String>] = [:]
        for d in Set(elementos.map { $0.url.deletingLastPathComponent().path }) {
            ocupados[d] = Set(((try? Disco.hijos(URL(fileURLWithPath: d))) ?? []).map(clave))
        }
        for e in elementos { ocupados[e.url.deletingLastPathComponent().path]?.remove(clave(e.url.lastPathComponent)) }
        var veces: [String: Int] = [:]
        for (e, n) in zip(elementos, nuevos) { veces[e.url.deletingLastPathComponent().path + "/" + clave(n), default: 0] += 1 }
        return elementos.indices.map { i in
            let u = elementos[i].url, dir = u.deletingLastPathComponent().path, n = nuevos[i]
            var p = Motor.problema(n)
            if p == nil, veces[dir + "/" + clave(n)]! > 1 { p = "Nombre repetido" }
            if p == nil, ocupados[dir]!.contains(clave(n)) { p = "Ya existe en la carpeta" }
            return Previa(id: i, url: u, antes: u.lastPathComponent, despues: n, problema: p)
        }
    }
}
