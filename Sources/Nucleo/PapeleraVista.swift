import Darwin
import Foundation

/// Un elemento que está en la Papelera.
public struct EnPapelera: Hashable {
    public let url: URL
    public let nombre: String
    public let esCarpeta: Bool
    /// nil si no se conoce (las carpetas se calculan aparte).
    public var tamano: Int64?
    public let fecha: Date
    /// De dónde salió, si lo envió esta app.
    public let origen: URL?
    public let id: UInt64?
    public init(url: URL, nombre: String, esCarpeta: Bool, tamano: Int64?, fecha: Date, origen: URL?, id: UInt64?) {
        self.url = url; self.nombre = nombre; self.esCarpeta = esCarpeta; self.tamano = tamano; self.fecha = fecha; self.origen = origen; self.id = id
    }
    public init(leyendo u: URL, origen: URL?) {
        let e = Elemento(url: u)
        let carpeta = e.esCarpeta || e.esPaquete
        self.init(url: u, nombre: e.nombre, esCarpeta: carpeta, tamano: carpeta ? nil : e.tamano, fecha: e.modificado, origen: origen, id: Disco.identidad(u))
    }
}

/// Recuerda de dónde salió lo que esta app envía a la Papelera. macOS no se lo dice a las apps sin Acceso total al disco.
public final class RegistroPapelera {
    struct Ficha: Codable { let original: String; let id: UInt64? }
    private var fichas: [String: Ficha] = [:]
    private let archivo: URL?
    private let cerrojo = NSLock()
    /// Sin archivo, vive solo en memoria.
    public init(archivo: URL?) {
        self.archivo = archivo
        if let archivo, let d = try? Data(contentsOf: archivo) { fichas = (try? JSONDecoder().decode([String: Ficha].self, from: d)) ?? [:] }
    }
    public func anotar(original: URL, enPapelera t: URL) {
        cerrojo.withLock { fichas[t.path] = Ficha(original: original.path, id: Disco.identidad(t)); guardar() }
    }
    public func origen(_ t: URL) -> URL? {
        guard let f = cerrojo.withLock({ fichas[t.path] }) else { return nil }
        // Otro archivo pudo ocupar el mismo nombre después: la identidad manda.
        if let id = f.id, let ahora = Disco.identidad(t), id != ahora { return nil }
        return URL(fileURLWithPath: f.original)
    }
    /// Lo enviado por esta app que sigue en la Papelera. De paso olvida lo que ya no está.
    public func presentes() -> [URL] {
        let todas = cerrojo.withLock { fichas }
        let r = todas.filter { t, f in
            let u = URL(fileURLWithPath: t)
            return Disco.existe(u) && (f.id == nil || Disco.identidad(u) == nil || f.id == Disco.identidad(u))
        }
        // Un disco desconectado no es motivo para olvidar: solo se borran fichas cuya carpeta sí está.
        let fuera = todas.keys.filter { r[$0] == nil && Disco.existe(URL(fileURLWithPath: $0).deletingLastPathComponent()) }
        if !fuera.isEmpty { cerrojo.withLock { fuera.forEach { fichas[$0] = nil }; guardar() } }
        return r.keys.map { URL(fileURLWithPath: $0) }
    }
    private func guardar() {
        guard let archivo, let d = try? JSONEncoder().encode(fichas) else { return }
        try? FileManager.default.createDirectory(at: archivo.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? d.write(to: archivo, options: .atomic)
        chmod(archivo.path, 0o600)
    }
}

/// Papelera que además apunta el origen de lo que recibe.
public final class PapeleraAnotada: Papelera {
    public let base: Papelera, registro: RegistroPapelera
    public init(_ b: Papelera, _ r: RegistroPapelera) { base = b; registro = r }
    public func enviar(_ u: URL) throws -> URL {
        let t = try base.enviar(u)
        registro.anotar(original: u, enPapelera: t)
        return t
    }
}

/// Forma de llegar a la Papelera. Se usa fuera del hilo principal.
public protocol FuentePapelera: AnyObject {
    func listar() throws -> [EnPapelera]
    /// Deja el elemento en un lugar donde la app puede trabajar con él y dice cuál.
    func traer(_ x: EnPapelera) throws -> URL
}

/// Lee las carpetas de la Papelera directamente.
public final class FuenteDirecta: FuentePapelera {
    let zonas: () -> [URL], registro: RegistroPapelera, cajas: Bool
    /// `cajas`: la Papelera falsa guarda cada elemento dentro de una carpeta propia.
    public init(zonas: @escaping () -> [URL], registro: RegistroPapelera, cajas: Bool = false) { self.zonas = zonas; self.registro = registro; self.cajas = cajas }
    public func listar() throws -> [EnPapelera] {
        var r: [EnPapelera] = []
        for (i, z) in zonas().enumerated() {
            let hijos: [String]
            do { hijos = try Disco.hijos(z) } catch let e as ErrorArchivos {
                // La Papelera de otro disco puede no existir o no dejarse leer; la principal sí importa.
                if i == 0, e.codigo != ENOENT { throw e }
                continue
            }
            for h in hijos where h != ".DS_Store" {
                let u = z.hijo(h)
                for x in cajas ? ((try? Disco.hijos(u)) ?? []).map({ u.hijo($0) }) : [u] {
                    r.append(autoreleasepool { EnPapelera(leyendo: x, origen: registro.origen(x)) })
                }
            }
        }
        return r
    }
    public func traer(_ x: EnPapelera) throws -> URL { x.url }
}

/// Solo lo que envió esta app: no necesita ningún permiso.
public final class FuentePropia: FuentePapelera {
    let registro: RegistroPapelera
    public init(_ r: RegistroPapelera) { registro = r }
    public func listar() throws -> [EnPapelera] { registro.presentes().map { EnPapelera(leyendo: $0, origen: registro.origen($0)) } }
    public func traer(_ x: EnPapelera) throws -> URL { x.url }
}

/// Le pide a Finder la lista y los traslados. Requiere el permiso «Automatización › Finder».
/// Los nombres viajan como argumentos, nunca dentro del guion.
public final class FuenteFinder: FuentePapelera {
    let registro: RegistroPapelera, paso: URL
    /// `paso`: carpeta privada de la app, en el mismo disco que la carpeta personal.
    public init(registro: RegistroPapelera, paso: URL) { self.registro = registro; self.paso = paso }

    public static let guionListar = """
    function run() {
      const it = Application('Finder').trash.items
      const u = it.url()
      if (!u.length) return '[]'
      const n = it.name(), s = it.size(), d = it.modificationDate(), c = it.class()
      if ([n, s, d, c].some(x => x.length !== u.length)) throw new Error('CAMBIO')
      return JSON.stringify(u.map((x, i) => ({ u: x, n: n[i], s: typeof s[i] === 'number' ? s[i] : null, d: d[i] ? d[i].getTime() / 1000 : 0, c: String(c[i]) })))
    }
    """
    public static let guionTraer = """
    function run(a) {
      const f = Application('Finder'), i = f.trash.items.url().indexOf(a[0])
      if (i < 0) throw new Error('NOESTA')
      const x = f.trash.items[i]
      if (x.url() !== a[0]) throw new Error('CAMBIO')
      return f.move(x, { to: Path(a[1]), replacing: false }).url()
    }
    """
    private struct Fila: Decodable { let u: String; let n: String; let s: Double?; let d: Double; let c: String }

    public func listar() throws -> [EnPapelera] { try Self.interpretar(guion(Self.guionListar, [])) { registro.origen($0) } }
    public static func interpretar(_ s: String, origen: (URL) -> URL?) throws -> [EnPapelera] {
        guard let f = try? JSONDecoder().decode([Fila].self, from: Data(s.utf8)) else { throw ErrorArchivos("Finder dio una respuesta que no se entiende.") }
        return f.compactMap { x in
            guard let u = URL(string: x.u), u.isFileURL else { return nil }
            // Sin la barra final de las carpetas, para que las rutas se puedan comparar.
            let limpia = u.deletingLastPathComponent().hijo(u.lastPathComponent)
            let dir = x.u.hasSuffix("/")
            return EnPapelera(url: limpia, nombre: limpia.lastPathComponent, esCarpeta: dir, tamano: x.s.map { Int64($0) }, fecha: x.d > 0 ? Date(timeIntervalSince1970: x.d) : .distantPast, origen: origen(limpia), id: Disco.identidad(limpia))
        }
    }
    public func traer(_ x: EnPapelera) throws -> URL {
        let caja = paso.hijo(Disco.prefijoPaso + UUID().uuidString)
        try FileManager.default.createDirectory(at: caja, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            var t = x.url.absoluteString
            if x.esCarpeta, !t.hasSuffix("/") { t += "/" }
            _ = try guion(Self.guionTraer, [t, caja.path])
            guard let n = try Disco.hijos(caja).first(where: { $0 != ".DS_Store" }) else { throw ErrorArchivos("Finder no pudo sacar el elemento de la Papelera.") }
            let r = caja.hijo(n)
            if let id = x.id, let ahora = Disco.identidad(r), id != ahora { throw ErrorArchivos("La Papelera cambió mientras tanto. Lo que se movió está en «\(caja.path)».") }
            return r
        } catch { rmdir(caja.path); throw error }
    }
    private func guion(_ g: String, _ a: [String]) throws -> String {
        let p = Process(), sal = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-l", "JavaScript", "-e", g] + a
        p.standardInput = FileHandle.nullDevice; p.standardOutput = sal; p.standardError = err
        try p.run()
        let corte = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 120, execute: corte)
        let d = sal.fileHandleForReading.readDataToEndOfFile(), e = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit(); corte.cancel()
        if p.terminationStatus == 0 { return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .newlines) }
        if e.contains("-1743") { throw ErrorArchivos("Falta el permiso para que Finder enseñe la Papelera.", codigo: EPERM) }
        if e.contains("NOESTA") { throw ErrorArchivos(errno: ENOENT) }
        throw ErrorArchivos(e.contains("CAMBIO") ? "La Papelera cambió mientras se leía. Vuelve a intentarlo." : "Finder no pudo hacerlo.")
    }
}

extension Disco {
    /// Carpetas privadas por las que pasa lo que Finder saca de la Papelera.
    public static let prefijoPaso = "paso-"

    static func bloqueado(_ s: stat) -> Bool { s.st_flags & UInt32(UF_IMMUTABLE | UF_APPEND) != 0 }
    /// ¿Hay algo bloqueado en este árbol? No sigue enlaces.
    static func tieneBloqueados(_ u: URL) -> Bool {
        guard let s = info(u) else { return false }
        if bloqueado(s) { return true }
        return esDir(s) && ((try? hijos(u)) ?? []).contains { tieneBloqueados(u.hijo($0)) }
    }

    /// Borra para siempre `nombre` dentro del directorio abierto `dir`. Trabaja con descriptores, así que ni un enlace simbólico
    /// ni un cambio de última hora en la ruta pueden sacarlo de ahí: un enlace se quita, su destino no se toca.
    static func borrar(en dir: Int32, _ nombre: String, disco: dev_t, _ t: Trabajo) throws {
        if t.cancelado { throw Cancelado() }
        var s = stat()
        guard fstatat(dir, nombre, &s, AT_SYMLINK_NOFOLLOW) == 0 else { throw ErrorArchivos(errno: errno) }
        guard s.st_dev == disco else { throw ErrorArchivos("Contiene otro disco y no se borra.") }
        if bloqueado(s) {
            let f = openat(dir, nombre, O_RDONLY | O_SYMLINK | O_NONBLOCK)
            if f >= 0 { fchflags(f, s.st_flags & ~UInt32(UF_IMMUTABLE | UF_APPEND)); close(f) }
        }
        if esDir(s) {
            var f = openat(dir, nombre, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            if f < 0, errno == EACCES { fchmodat(dir, nombre, 0o700, AT_SYMLINK_NOFOLLOW); f = openat(dir, nombre, O_RDONLY | O_DIRECTORY | O_NOFOLLOW) }
            guard f >= 0 else { throw ErrorArchivos(errno: errno) }
            defer { close(f) }
            if s.st_mode & 0o700 != 0o700 { fchmod(f, 0o700) }
            // Algunas carpetas llevan una regla que prohíbe borrarlas.
            if let acl = acl_init(0) { acl_set_fd_np(f, acl, ACL_TYPE_EXTENDED); acl_free(UnsafeMutableRawPointer(acl)) }
            guard let d = fdopendir(dup(f)) else { throw ErrorArchivos(errno: errno) }
            var n: [String] = []
            while let e = readdir(d) {
                let x = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }
                if x != ".", x != ".." { n.append(x) }
            }
            closedir(d)
            for x in n { try borrar(en: f, x, disco: disco, t) }
        }
        guard unlinkat(dir, nombre, esDir(s) ? AT_REMOVEDIR : 0) == 0 else { throw ErrorArchivos(errno: errno) }
    }
}

extension Motor {
    public static let codigoBloqueado: Int32 = -77

    /// Saca un elemento de la Papelera y lo deja exactamente en `destino`. Si está ocupado, pregunta.
    /// En otro disco se copia y lo de la Papelera se queda, para no borrar nada sin pedirlo.
    public func restaurar(_ u: URL, id: UInt64? = nil, a destino: URL, trabajo t: Trabajo = Trabajo(), resolver: Resolver) -> Resultado {
        var r = Resultado()
        let padre = destino.deletingLastPathComponent()
        do {
            try permitir(u); try permitir(destino)
            try comprobar(u, id)
            var s = stat()
            guard stat(padre.path, &s) == 0, Disco.esDir(s) else { throw ErrorArchivos("La carpeta donde estaba ya no existe.", codigo: ENOENT) }
            guard Disco.volumen(u) == s.st_dev else { return copiar([u], a: padre, trabajo: t, resolver: resolver) }
            var d = destino, libre = false, reemplazar = false
            if Disco.existe(d) {
                switch resolver(Conflicto(origen: u, destino: d)) {
                case .cancelar: r.cancelado = true; return r
                case .omitir: r.omitidos = 1; return r
                case .conservarAmbos: d = Self.nombreLibre(d); libre = true
                case .reemplazar: reemplazar = true
                }
            }
            let f = try colocar(u, d, libre: libre, reemplazar: reemplazar, copia: false, &r)
            r.pasos.append(.creado(f, id: Disco.identidad(f)))
            r.finales = [f]
        } catch { r.fallos = [Fallo(url: destino, error: Self.aError(error))] }
        return r
    }

    /// Borra para siempre. Solo acepta elementos que estén de verdad dentro de `zonasBorrado`; nunca la propia zona.
    /// Los bloqueados no se tocan salvo que se pida con `bloqueados`.
    public func eliminarDefinitivamente(_ lista: [(url: URL, id: UInt64?)], bloqueados: Bool = false, trabajo t: Trabajo = Trabajo()) -> Resultado {
        var r = Resultado()
        let zonas = zonasBorrado().map { Vigilante.real($0.path) }.filter { $0.count > 1 }
        t.total(Int64(lista.count))
        for (u, id) in lista {
            if t.cancelado { r.cancelado = true; break }
            t.actual(u.lastPathComponent)
            do {
                try permitir(u)
                let n = u.lastPathComponent, padre = Vigilante.real(u.deletingLastPathComponent().path)
                guard !["", ".", "..", "/"].contains(n), zonas.contains(where: { padre == $0 || padre.hasPrefix($0 + "/") }), !zonas.contains(padre + "/" + n) else {
                    throw ErrorArchivos("No está en la Papelera y no se borra.", codigo: EPERM)
                }
                try comprobar(u, id)
                if !bloqueados, Disco.tieneBloqueados(u) { throw ErrorArchivos("Está bloqueado o contiene algo bloqueado.", codigo: Self.codigoBloqueado) }
                let f = open(padre, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
                guard f >= 0 else { throw ErrorArchivos(errno: errno) }
                defer { close(f) }
                // La carpeta abierta y el elemento tienen que ser los que se comprobaron, aunque la ruta haya cambiado entretanto.
                var s = stat(), e = stat(), donde = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
                guard fstat(f, &s) == 0, fcntl(f, F_GETPATH, &donde) == 0, String(cString: donde) == padre, fstatat(f, n, &e, AT_SYMLINK_NOFOLLOW) == 0,
                      id == nil || Disco.identidad(u) == nil || UInt64(e.st_ino) == id else { throw ErrorArchivos("El elemento cambió desde entonces y no se toca.") }
                try Disco.borrar(en: f, n, disco: s.st_dev, t)
                r.finales.append(u)
            } catch is Cancelado { r.cancelado = true; break } catch { r.fallos.append(Fallo(url: u, error: Self.aError(error))) }
            t.sumar(1)
        }
        return r
    }

    /// Manda a la Papelera una app y los restos elegidos. Primero la app: si no se puede, no se toca nada más.
    public func desinstalar(_ app: (url: URL, id: UInt64?), restos: [(url: URL, id: UInt64?)], biblioteca: URL, trabajo t: Trabajo = Trabajo()) -> Resultado {
        var r = Resultado()
        let bib = Vigilante.real(biblioteca.path)
        t.total(Int64(1 + restos.count))
        for (i, x) in ([app] + restos).enumerated() {
            if t.cancelado { r.cancelado = true; break }
            t.actual(x.url.lastPathComponent)
            do {
                try permitir(x.url)
                if i == 0 { guard x.url.pathExtension.lowercased() == "app" else { throw ErrorArchivos("No es una app.") } } else {
                    // Los restos solo pueden ser cosas concretas de las carpetas conocidas de Biblioteca, nunca esas carpetas.
                    let p = Vigilante.real(x.url.deletingLastPathComponent().path)
                    guard Desinstalador.zonas.contains(where: { p == bib + "/" + $0 }) else { throw ErrorArchivos("Está fuera de Biblioteca y no se toca.", codigo: EPERM) }
                }
                try comprobar(x.url, x.id)
                r.pasos.append(.papelera(original: x.url, enPapelera: try papelera.enviar(x.url), id: x.id))
            } catch {
                r.fallos.append(Fallo(url: x.url, error: Self.aError(error)))
                if i == 0 { break }
            }
            t.sumar(1)
        }
        return r
    }
}

// MARK: Con elementos que otro (Finder) puede tener que sacar primero
extension Motor {
    /// Si algo salió de la Papelera y no llegó a su destino, vuelve a ella con su origen apuntado.
    private func devolver(_ u: URL, _ x: EnPapelera, _ registro: RegistroPapelera) -> Fallo? {
        guard u.path != x.url.path else { return nil }
        defer { rmdir(u.deletingLastPathComponent().path) }
        guard Disco.existe(u) else { return nil }
        do {
            let t = try papelera.enviar(u)
            registro.anotar(original: x.origen ?? x.url, enPapelera: t)
            return nil
        } catch { return Fallo(url: x.url, error: ErrorArchivos("No se pudo devolver a la Papelera. Está en «\(u.path)».")) }
    }
    public func restaurar(_ x: EnPapelera, de f: FuentePapelera, a destino: URL, registro: RegistroPapelera, trabajo t: Trabajo = Trabajo(), resolver: Resolver) -> Resultado {
        var r = Resultado()
        do {
            // Antes de sacarla: si no hay a dónde ir, no se mueve nada.
            var s = stat()
            guard stat(destino.deletingLastPathComponent().path, &s) == 0 else { throw ErrorArchivos("La carpeta donde estaba ya no existe.", codigo: ENOENT) }
            let u = try f.traer(x)
            r = restaurar(u, id: x.id, a: destino, trabajo: t, resolver: resolver)
            if let m = devolver(u, x, registro) { r.fallos.append(m) }
        } catch { r.fallos = [Fallo(url: destino, error: Self.aError(error))] }
        return r
    }
    public func eliminar(_ lista: [EnPapelera], de f: FuentePapelera, registro: RegistroPapelera, bloqueados: Bool = false, trabajo t: Trabajo = Trabajo()) -> Resultado {
        var r = Resultado()
        t.total(Int64(lista.count))
        for x in lista {
            if t.cancelado { r.cancelado = true; break }
            t.actual(x.nombre)
            do {
                let u = try f.traer(x), y = eliminarDefinitivamente([(u, x.id)], bloqueados: bloqueados, trabajo: t.hijo())
                if y.finales.isEmpty == false { r.finales.append(x.url) }
                r.fallos += y.fallos.map { Fallo(url: x.url, error: $0.error) }
                if y.cancelado { r.cancelado = true }
                if let m = devolver(u, x, registro) { r.fallos.append(m) }
            } catch { r.fallos.append(Fallo(url: x.url, error: Self.aError(error))) }
            t.sumar(1)
        }
        return r
    }
}
