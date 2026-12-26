import Foundation

public enum Decision { case reemplazar, conservarAmbos, omitir, cancelar }

public struct Conflicto {
    public let origen: URL
    public let destino: URL
}

public struct ErrorArchivos: LocalizedError, Equatable {
    public let codigo: Int32
    public let texto: String
    public var errorDescription: String? { texto }

    public init(_ texto: String, codigo: Int32 = 0) { self.texto = texto; self.codigo = codigo }

    /// Mensaje claro a partir de un código del sistema.
    public init(errno e: Int32) {
        codigo = e
        switch e {
        case EACCES, EPERM: texto = "No tienes permiso, o el elemento está bloqueado."
        case ENOSPC, EDQUOT: texto = "No queda espacio suficiente en el disco."
        case EEXIST, ENOTEMPTY: texto = "Ya hay un elemento con ese nombre."
        case ENOENT: texto = "El elemento ya no está en ese lugar."
        case ENAMETOOLONG: texto = "El nombre o la ruta son demasiado largos."
        case EROFS: texto = "El disco es de solo lectura."
        case EFBIG: texto = "El archivo es demasiado grande para el formato de ese disco."
        case EBUSY: texto = "El elemento está en uso."
        case EINVAL, EILSEQ: texto = "El disco no admite ese nombre."
        case EIO, ENXIO: texto = "Error al leer o escribir en el disco."
        default: texto = "No se pudo completar: " + String(cString: strerror(e))
        }
    }
}

/// Lo que de verdad pasó en disco, para poder deshacerlo en orden inverso.
public enum Paso: Equatable {
    case movido(de: URL, a: URL, id: UInt64?)
    case creado(URL, id: UInt64?)
    case papelera(original: URL, enPapelera: URL, id: UInt64?)
}

public struct Fallo {
    public let url: URL
    public let error: ErrorArchivos
    public init(url: URL, error: ErrorArchivos) { self.url = url; self.error = error }
}

public struct Resultado {
    public var pasos: [Paso] = []
    public var fallos: [Fallo] = []
    public var omitidos = 0
    public var cancelado = false
    /// Elementos que quedaron en el destino, para seleccionarlos.
    public var finales: [URL] = []
    public init() {}
}

/// La Papelera se inyecta: la app usa la del sistema y las pruebas, una carpeta propia.
public protocol Papelera: AnyObject {
    func enviar(_ url: URL) throws -> URL
}

public final class PapeleraSistema: Papelera {
    public init() {}
    public func enviar(_ url: URL) throws -> URL {
        var salida: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &salida)
        guard let s = salida as URL? else { throw ErrorArchivos("La Papelera no indicó dónde quedó el elemento.") }
        return s
    }
}

/// Papelera falsa: una carpeta normal. Para elementos de otro disco usa una carpeta `.papelera` en ese disco.
public final class PapeleraDeCarpeta: Papelera {
    public let carpeta: URL
    public var falla = false
    public init(_ c: URL) { carpeta = c }
    public func enviar(_ url: URL) throws -> URL {
        if falla { throw ErrorArchivos("La Papelera no está disponible.") }
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        var base = carpeta
        if Disco.volumen(carpeta) != Disco.volumen(url.deletingLastPathComponent()) {
            base = (try? url.deletingLastPathComponent().resourceValues(forKeys: [.volumeURLKey]))?.volume?.hijo(".papelera") ?? carpeta
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        }
        let caja = base.hijo(UUID().uuidString)
        try FileManager.default.createDirectory(at: caja, withIntermediateDirectories: true)
        let d = caja.hijo(url.lastPathComponent)
        do { try Disco.renombrar(url, d) } catch { rmdir(caja.path); throw error }
        return d
    }
}

/// Progreso y cancelación de una operación. Seguro entre hilos.
public final class Trabajo {
    public struct Progreso {
        public var hecho: Int64 = 0
        public var total: Int64 = 0
        public var actual = ""
        public init(hecho: Int64 = 0, total: Int64 = 0, actual: String = "") { self.hecho = hecho; self.total = total; self.actual = actual }
        public var fraccion: Double { total > 0 ? min(1, Double(hecho) / Double(total)) : 0 }
    }
    private let cerrojo = NSLock()
    private var p = Progreso()
    private var fin = false
    private var ultimo = DispatchTime(uptimeNanoseconds: 0)
    private var proceso: Process?
    /// Se llama en el hilo de la operación, como mucho unas 12 veces por segundo.
    public var alProgresar: ((Progreso) -> Void)?

    private var padre: Trabajo?
    public init() {}
    /// Se cancela con este, pero lleva su propia cuenta.
    func hijo() -> Trabajo { let t = Trabajo(); t.padre = self; return t }
    public var cancelado: Bool { cerrojo.withLock { fin } || padre?.cancelado == true }
    public var progreso: Progreso { cerrojo.withLock { p } }
    public func cancelar() {
        let pr: Process? = cerrojo.withLock { fin = true; return proceso }
        if let pr, pr.isRunning { pr.terminate() }
    }
    func asignar(_ x: Process?) { cerrojo.withLock { proceso = x } }

    func total(_ t: Int64) { cerrojo.withLock { p.total += t }; avisar(true) }
    func actual(_ s: String) { cerrojo.withLock { p.actual = s }; avisar(false) }
    func sumar(_ n: Int64) { cerrojo.withLock { p.hecho += n }; avisar(false) }
    private func avisar(_ ya: Bool) {
        guard let f = alProgresar else { return }
        let ahora = DispatchTime.now()
        let copia: Progreso? = cerrojo.withLock {
            if !ya, ahora.uptimeNanoseconds - ultimo.uptimeNanoseconds < 80_000_000 { return nil }
            ultimo = ahora
            return p
        }
        if let copia { f(copia) }
    }
}
