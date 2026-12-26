import Darwin
import Foundation

/// Operaciones de archivos. Se llaman fuera del hilo principal y devuelven lo que pasó de verdad.
///
/// Reglas: nunca se sobrescribe sin una decisión; se copia a un nombre temporal y se renombra al final; entre discos el
/// original solo se retira (a la Papelera) tras comparar la copia; si algo falla o se cancela, el original queda como estaba.
public final class Motor {
    public let papelera: Papelera
    /// Si está puesta, el motor se niega a tocar nada fuera de esta carpeta (modo de pruebas).
    public let raizPermitida: URL?
    /// Otras carpetas admitidas en ese modo (los discos de imagen de las pruebas).
    public var otrasRaices: [URL] = []
    /// Únicos lugares donde se puede borrar para siempre: la Papelera y la carpeta de paso de la app.
    public var zonasBorrado: () -> [URL] = { [] }
    /// Puntos de intervención para las pruebas.
    public struct Ganchos {
        public var trasCopiar: ((URL) -> Void)?
        public var antesDeColocar: ((URL) -> Void)?
        public var sinClonar = false
        public var sinComprobarEspacio = false
    }
    public var ganchos = Ganchos()

    public init(papelera: Papelera, raizPermitida: URL? = nil) {
        self.papelera = papelera
        self.raizPermitida = raizPermitida
    }

    public typealias Resolver = (Conflicto) -> Decision

    func permitir(_ u: URL) throws {
        guard let raiz = raizPermitida else { return }
        let p = Vigilante.real(u.deletingLastPathComponent().path) + "/" + u.lastPathComponent
        guard ([raiz] + otrasRaices).map({ Vigilante.real($0.path) }).contains(where: { p == $0 || p.hasPrefix($0 + "/") }) else { throw ErrorArchivos("Fuera de la carpeta de pruebas.", codigo: EPERM) }
    }

    static func aError(_ e: Error) -> ErrorArchivos {
        if let x = e as? ErrorArchivos { return x }
        let n = e as NSError
        if n.domain == NSPOSIXErrorDomain { return ErrorArchivos(errno: Int32(n.code)) }
        if let u = n.userInfo[NSUnderlyingErrorKey] as? NSError, u.domain == NSPOSIXErrorDomain { return ErrorArchivos(errno: Int32(u.code)) }
        return ErrorArchivos(n.localizedDescription, codigo: Int32(truncatingIfNeeded: n.code))
    }

    // MARK: Copiar y mover

    public func copiar(_ origenes: [URL], a carpeta: URL, trabajo: Trabajo = Trabajo(), resolver: Resolver) -> Resultado {
        transferir(origenes, a: carpeta, mover: false, trabajo, resolver)
    }
    public func mover(_ origenes: [URL], a carpeta: URL, trabajo: Trabajo = Trabajo(), resolver: Resolver) -> Resultado {
        transferir(origenes, a: carpeta, mover: true, trabajo, resolver)
    }

    /// Quita los que ya van dentro de otro elegido.
    static func sinAnidados(_ urls: [URL]) -> [URL] {
        var vistos = Set<String>()
        let rutas = Set(urls.map(\.path))
        return urls.filter { u in
            guard vistos.insert(u.path).inserted else { return false }
            var p = u.deletingLastPathComponent().path
            while p != "/", !p.isEmpty {
                if rutas.contains(p) { return false }
                p = (p as NSString).deletingLastPathComponent
            }
            return true
        }
    }

    private func transferir(_ origenes: [URL], a carpeta: URL, mover: Bool, _ t: Trabajo, _ resolver: Resolver) -> Resultado {
        var r = Resultado()
        let lista = Self.sinAnidados(origenes)
        var devDestino: Int32 = -1
        var sd = stat()
        if stat(carpeta.path, &sd) == 0 { devDestino = sd.st_dev }
        // Tamaño total, para el progreso y para comprobar el espacio antes de escribir nada.
        var pesos: [Int64] = []
        var hacenFalta: Int64 = 0
        for o in lista {
            if t.cancelado { break }
            let mismoDisco = Disco.volumen(o) == devDestino
            let peso = mover && mismoDisco ? 1 : max(1, Listado.tamanoTotal(o, seguir: { !t.cancelado }).bytes)
            pesos.append(peso)
            if !mismoDisco { hacenFalta += peso }
        }
        t.total(pesos.reduce(0, +))
        if !ganchos.sinComprobarEspacio, hacenFalta > 0, let libre = Self.espacioLibre(carpeta), hacenFalta > libre {
            let e = ErrorArchivos(errno: ENOSPC)
            r.fallos = lista.map { Fallo(url: $0, error: e) }
            return r
        }
        for (i, o) in lista.enumerated() {
            if t.cancelado { r.cancelado = true; break }
            t.actual(o.lastPathComponent)
            let antes = t.progreso.hecho
            do {
                if try !uno(o, carpeta, mover, t, resolver, &r) { r.cancelado = true; break }
            } catch is Cancelado {
                r.cancelado = true
                break
            } catch {
                r.fallos.append(Fallo(url: o, error: Self.aError(error)))
            }
            // Cuadra el progreso aunque el elemento se clonara, se omitiera o fallara.
            t.sumar(antes + pesos[i] - t.progreso.hecho)
        }
        return r
    }

    public static func espacioLibre(_ u: URL) -> Int64? {
        let v = try? u.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let m = max(v?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(v?.volumeAvailableCapacity ?? 0))
        return v == nil ? nil : m
    }

    /// Devuelve false si la persona eligió cancelar.
    private func uno(_ o: URL, _ carpeta: URL, _ mover: Bool, _ t: Trabajo, _ resolver: Resolver, _ r: inout Resultado) throws -> Bool {
        try permitir(o); try permitir(carpeta.hijo("x"))
        guard let so = Disco.info(o) else { throw ErrorArchivos(errno: errno) }
        var sc = stat()
        guard stat(carpeta.path, &sc) == 0 else { throw ErrorArchivos(errno: errno) }
        guard Disco.esDir(sc) else { throw ErrorArchivos("El destino no es una carpeta.") }
        if Disco.esDir(so), Disco.contiene(so, carpeta) {
            throw ErrorArchivos(mover ? "No se puede mover una carpeta dentro de sí misma." : "No se puede copiar una carpeta dentro de sí misma.")
        }
        var destino = carpeta.hijo(o.lastPathComponent)
        var libre = false          // buscar un nombre libre en vez de fallar si está ocupado
        var reemplazar = false
        if let sd = Disco.info(destino) {
            if Disco.mismo(so, sd), Self.mismaCarpeta(o.deletingLastPathComponent(), sc) {
                if mover { r.omitidos += 1; r.finales.append(o); return true }   // ya está ahí
                destino = Self.nombreLibre(destino, copia: true)
                libre = true
            } else {
                switch resolver(Conflicto(origen: o, destino: destino)) {
                case .cancelar: return false
                case .omitir: r.omitidos += 1; return true
                case .conservarAmbos: destino = Self.nombreLibre(destino); libre = true
                case .reemplazar:
                    // Reemplazar una carpeta que contiene el original se llevaría el original por delante.
                    if Disco.esDir(sd), Disco.contiene(sd, o.deletingLastPathComponent()) {
                        throw ErrorArchivos("No se puede reemplazar una carpeta que contiene el elemento.")
                    }
                    if Disco.mismo(so, sd) { r.omitidos += 1; return true }  // el mismo archivo con dos enlaces duros
                    reemplazar = true
                }
            }
        }
        if t.cancelado { throw Cancelado() }

        if mover, so.st_dev == sc.st_dev {
            let final = try colocar(o, destino, libre: libre, reemplazar: reemplazar, copia: false, &r)
            r.pasos.append(.movido(de: o, a: final, id: Disco.identidad(final)))
            r.finales.append(final)
            return true
        }

        let tmp = Disco.temporal(en: carpeta)
        do {
            try copiarArbol(o, tmp, raiz: true, t)
            ganchos.trasCopiar?(tmp)
            if mover {
                guard try Disco.iguales(o, tmp, t) else { throw ErrorArchivos("La copia no coincide con el original; no se ha movido.") }
            }
            if t.cancelado { throw Cancelado() }
            // Un elemento bloqueado no se puede renombrar: el bloqueo se repone después.
            var bloqueo: UInt32 = 0
            if let s = Disco.info(tmp), s.st_flags & UInt32(UF_IMMUTABLE | UF_APPEND) != 0 {
                bloqueo = s.st_flags
                lchflags(tmp.path, s.st_flags & ~UInt32(UF_IMMUTABLE | UF_APPEND))
            }
            let final = try colocar(tmp, destino, libre: libre, reemplazar: reemplazar, copia: !mover && libre, &r)
            // Los permisos especiales (ACL) de la raíz se ponen al final: algunos prohíben renombrar.
            _ = copyfile(o.path, final.path, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_NOFOLLOW))
            if bloqueo != 0 { lchflags(final.path, bloqueo) }
            r.pasos.append(.creado(final, id: Disco.identidad(final)))
            r.finales.append(final)
        } catch {
            Disco.limpiarTemporal(tmp)
            throw error
        }
        if mover {
            let id = Disco.identidad(o)
            // Lo que se comparó ya no es lo que hay: el original se queda.
            guard let ya = Disco.info(o), Disco.mismo(ya, so), Disco.esDir(so) || (ya.st_size == so.st_size && ya.st_mtimespec.tv_sec == so.st_mtimespec.tv_sec && ya.st_mtimespec.tv_nsec == so.st_mtimespec.tv_nsec) else {
                r.fallos.append(Fallo(url: o, error: ErrorArchivos("El original cambió mientras se copiaba. Se han dejado los dos.")))
                return true
            }
            do {
                let p = try papelera.enviar(o)
                r.pasos.append(.papelera(original: o, enPapelera: p, id: id))
            } catch {
                r.fallos.append(Fallo(url: o, error: ErrorArchivos("Se copió bien, pero el original no se pudo retirar y sigue en su sitio.")))
            }
        }
        return true
    }

    private static func mismaCarpeta(_ u: URL, _ s: stat) -> Bool {
        var x = stat()
        return stat(u.path, &x) == 0 && Disco.mismo(x, s)
    }

    /// Pone `de` en `destino` sin pisar nada. Al reemplazar, lo anterior va a la Papelera y vuelve si algo falla.
    func colocar(_ de: URL, _ destino: URL, libre: Bool, reemplazar: Bool, copia: Bool, _ r: inout Resultado) throws -> URL {
        var enPapelera: URL?
        var id: UInt64?
        if reemplazar {
            id = Disco.identidad(destino)
            enPapelera = try papelera.enviar(destino)
        }
        ganchos.antesDeColocar?(destino)
        var d = destino
        for _ in 0..<1000 {
            do {
                try Disco.renombrar(de, d)
                if let enPapelera { r.pasos.append(.papelera(original: destino, enPapelera: enPapelera, id: id)) }
                return d
            } catch let e as ErrorArchivos {
                if e.codigo == EEXIST, libre { d = Self.nombreLibre(destino, copia: copia); continue }
                if let enPapelera {
                    do { try Disco.renombrar(enPapelera, destino) } catch {
                        // No cabe volver atrás (alguien ocupó el sitio): queda en la Papelera y se puede deshacer.
                        r.pasos.append(.papelera(original: destino, enPapelera: enPapelera, id: id))
                    }
                }
                throw e
            }
        }
        throw ErrorArchivos(errno: EEXIST)
    }

    /// «informe.pdf» → «informe 2.pdf», o «informe copia.pdf» al duplicar.
    public static func nombreLibre(_ u: URL, copia: Bool = false) -> URL {
        let dir = u.deletingLastPathComponent()
        let nombre = u.lastPathComponent as NSString
        let s = Disco.info(u)
        let carpetaSimple = s.map(Disco.esDir) == true && (try? u.resourceValues(forKeys: [.isPackageKey]))?.isPackage != true
        var ext = carpetaSimple ? "" : nombre.pathExtension
        var base = ext.isEmpty ? nombre as String : nombre.deletingPathExtension
        if ext.lowercased() == "gz" || ext.lowercased() == "bz2" || ext.lowercased() == "xz", base.lowercased().hasSuffix(".tar") {
            base = String(base.dropLast(4)); ext = "tar." + ext
        }
        let cola = ext.isEmpty ? "" : "." + ext
        // Si ya termina en « copia» o en « copia N» / « N», se sigue contando desde ahí.
        var n = copia ? 1 : 2
        if copia, let m = base.range(of: #" copia( \d+)?$"#, options: .regularExpression) {
            let num = base[m].split(separator: " ").last.flatMap { Int($0) } ?? 1
            base = String(base[..<m.lowerBound]); n = num + 1
        } else if !copia, let m = base.range(of: #" \d{1,4}$"#, options: .regularExpression), let num = Int(base[m].dropFirst()) {
            base = String(base[..<m.lowerBound]); n = num + 1
        }
        while true {
            let sufijo = copia ? (n == 1 ? " copia" : " copia \(n)") : " \(n)"
            var b = base
            while (b + sufijo + cola).utf8.count > 255, !b.isEmpty { b.removeLast() }
            let c = dir.hijo(b + sufijo + cola)
            if !Disco.existe(c) { return c }
            n += 1
        }
    }

    // MARK: Copia de un árbol

    private func copiarArbol(_ o: URL, _ d: URL, raiz: Bool, _ t: Trabajo) throws {
        if t.cancelado { throw Cancelado() }
        guard let s = Disco.info(o) else { throw ErrorArchivos(errno: errno) }
        switch s.st_mode & S_IFMT {
        case S_IFDIR:
            guard mkdir(d.path, 0o700) == 0 else { throw ErrorArchivos(errno: errno) }
            for h in try Disco.hijos(o) {
                try autoreleasepool { try copiarArbol(o.hijo(h), d.hijo(h), raiz: false, t) }
            }
            let f = COPYFILE_STAT | COPYFILE_XATTR | COPYFILE_NOFOLLOW | (raiz ? 0 : COPYFILE_ACL)
            if copyfile(o.path, d.path, nil, copyfile_flags_t(f)) != 0 {
                let e = errno
                if e != ENOTSUP && e != EPERM { throw ErrorArchivos(errno: e) }
            }
        case S_IFREG, S_IFLNK:
            if !ganchos.sinClonar, clonefile(o.path, d.path, UInt32(CLONE_NOFOLLOW) | (raiz ? 0 : UInt32(CLONE_ACL))) == 0 {
                t.sumar(Int64(s.st_size))
                return
            }
            try copiarDatos(o, d, raiz: raiz, t)
        default:
            throw ErrorArchivos("Contiene un elemento especial (\(o.lastPathComponent)) que no se puede copiar.")
        }
    }

    private final class Cuenta {
        let t: Trabajo
        var llevado: Int64 = 0
        init(_ t: Trabajo) { self.t = t }
    }

    private func copiarDatos(_ o: URL, _ d: URL, raiz: Bool, _ t: Trabajo) throws {
        guard let estado = copyfile_state_alloc() else { throw ErrorArchivos(errno: ENOMEM) }
        defer { copyfile_state_free(estado) }
        let cuenta = Cuenta(t)
        let cb: copyfile_callback_t = { que, etapa, estado, _, _, ctx in
            let c = Unmanaged<Cuenta>.fromOpaque(ctx!).takeUnretainedValue()
            if etapa == COPYFILE_ERR { return COPYFILE_QUIT }
            if que == COPYFILE_COPY_DATA, etapa == COPYFILE_PROGRESS {
                var n: off_t = 0
                copyfile_state_get(estado, UInt32(COPYFILE_STATE_COPIED), &n)
                c.t.sumar(Int64(n) - c.llevado)
                c.llevado = Int64(n)
            }
            return c.t.cancelado ? COPYFILE_QUIT : COPYFILE_CONTINUE
        }
        copyfile_state_set(estado, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(cb, to: UnsafeRawPointer.self))
        copyfile_state_set(estado, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(cuenta).toOpaque())
        let f = COPYFILE_DATA | COPYFILE_STAT | COPYFILE_XATTR | COPYFILE_NOFOLLOW | COPYFILE_EXCL | (raiz ? 0 : COPYFILE_ACL)
        let ok = withExtendedLifetime(cuenta) { copyfile(o.path, d.path, estado, copyfile_flags_t(f)) }
        let e = errno
        if t.cancelado { throw Cancelado() }
        if ok != 0 { throw ErrorArchivos(errno: e) }
        // Que los datos estén en el disco antes de dar la copia por buena.
        let fd = open(d.path, O_RDONLY | O_NOFOLLOW)
        if fd >= 0 {
            let r = fsync(fd), fe = errno
            close(fd)
            if r != 0, fe != ENOTSUP, fe != EINVAL { throw ErrorArchivos(errno: fe) }
        }
    }

    // MARK: Papelera, carpeta nueva y renombrar

    public func enviarAPapelera(_ urls: [URL], trabajo t: Trabajo = Trabajo()) -> Resultado {
        var r = Resultado()
        let lista = Self.sinAnidados(urls)
        t.total(Int64(lista.count))
        for u in lista {
            if t.cancelado { r.cancelado = true; break }
            t.actual(u.lastPathComponent)
            do {
                try permitir(u)
                let id = Disco.identidad(u)
                guard Disco.existe(u) else { throw ErrorArchivos(errno: ENOENT) }
                let p = try papelera.enviar(u)
                r.pasos.append(.papelera(original: u, enPapelera: p, id: id))
            } catch { r.fallos.append(Fallo(url: u, error: Self.aError(error))) }
            t.sumar(1)
        }
        return r
    }

    public func crearCarpeta(en dir: URL, nombre: String = "carpeta sin título") -> Resultado {
        var r = Resultado()
        var u = dir.hijo(nombre)
        do {
            try permitir(u)
            if let e = Self.problema(nombre) { throw ErrorArchivos(e) }
            for _ in 0..<1000 {
                if mkdir(u.path, 0o777) == 0 {
                    r.pasos = [.creado(u, id: Disco.identidad(u))]
                    r.finales = [u]
                    return r
                }
                guard errno == EEXIST else { throw ErrorArchivos(errno: errno) }
                u = Self.nombreLibre(dir.hijo(nombre))
            }
            throw ErrorArchivos(errno: EEXIST)
        } catch { r.fallos = [Fallo(url: u, error: Self.aError(error))] }
        return r
    }

    /// Motivo por el que un nombre no vale, o nil.
    public static func problema(_ n: String) -> String? {
        if n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "El nombre no puede estar vacío." }
        if n == "." || n == ".." { return "Ese nombre está reservado." }
        if n.contains("/") || n.contains(":") { return "El nombre no puede llevar «/» ni «:»." }
        if n.contains("\0") { return "El nombre contiene un carácter no válido." }
        if n.utf8.count > 255 { return "El nombre es demasiado largo." }
        return nil
    }

    private func renombrarPrimitivo(_ u: URL, _ nuevo: URL) throws {
        do { try Disco.renombrar(u, nuevo) } catch let e as ErrorArchivos {
            // Cambiar solo mayúsculas o la forma de las tildes: el «ocupado» es el propio elemento.
            func plegar(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
            if e.codigo == EEXIST, u.lastPathComponent != nuevo.lastPathComponent || u.path.utf8.elementsEqual(nuevo.path.utf8) == false,
               plegar(u.lastPathComponent) == plegar(nuevo.lastPathComponent),
               let a = Disco.info(u), let b = Disco.info(nuevo), Disco.mismo(a, b) {
                guard rename(u.path, nuevo.path) == 0 else { throw ErrorArchivos(errno: errno) }
                return
            }
            throw e
        }
    }

    public func renombrar(_ u: URL, a nombre: String) -> Resultado { renombrarLote([(u, nombre)]) }

    /// Renombra varios. Admite intercambios (a→b y b→a). Si uno falla, se deshace todo lo hecho.
    public func renombrarLote(_ cambios: [(URL, String)], trabajo t: Trabajo = Trabajo()) -> Resultado {
        var r = Resultado()
        let utiles = cambios.filter { !$0.0.lastPathComponent.utf8.elementsEqual($0.1.utf8) }
        guard !utiles.isEmpty else { r.finales = cambios.map(\.0); return r }
        t.total(Int64(utiles.count))
        var actual = utiles[0].0
        do {
            for (u, n) in utiles {
                actual = u
                try permitir(u)
                if let e = Self.problema(n) { throw ErrorArchivos(e) }
            }
            func clave(_ u: URL) -> String { u.path.precomposedStringWithCanonicalMapping.lowercased() }
            let destinos = utiles.map { $0.0.deletingLastPathComponent().hijo($0.1) }
            var repetidos = Set<String>()
            for d in destinos where !repetidos.insert(clave(d)).inserted {
                actual = d
                throw ErrorArchivos("Dos elementos quedarían con el mismo nombre.")
            }
            // Los que ocupan el nombre nuevo de otro pasan antes por un nombre temporal.
            var origenes = utiles.map(\.0)
            for i in utiles.indices where repetidos.contains(clave(origenes[i])) && clave(origenes[i]) != clave(destinos[i]) {
                actual = utiles[i].0
                if t.cancelado { throw Cancelado() }
                let tmp = Disco.temporal(en: actual.deletingLastPathComponent())
                try Disco.renombrar(actual, tmp)
                r.pasos.append(.movido(de: actual, a: tmp, id: Disco.identidad(tmp)))
                origenes[i] = tmp
            }
            for i in utiles.indices {
                actual = utiles[i].0
                if t.cancelado { throw Cancelado() }
                t.actual(actual.lastPathComponent)
                try renombrarPrimitivo(origenes[i], destinos[i])
                r.pasos.append(.movido(de: origenes[i], a: destinos[i], id: Disco.identidad(destinos[i])))
                r.finales.append(destinos[i])
                t.sumar(1)
            }
        } catch {
            let vuelta = deshacer(r.pasos)
            r.pasos = vuelta.pendientes
            r.finales = []
            if error is Cancelado { r.cancelado = true } else { r.fallos = [Fallo(url: actual, error: Self.aError(error))] }
            r.fallos += vuelta.fallos
        }
        return r
    }

    // MARK: Deshacer

    public struct Vuelta {
        /// Pasos que permiten rehacer.
        public var inversos: [Paso] = []
        /// Pasos que no se pudieron deshacer.
        public var pendientes: [Paso] = []
        public var fallos: [Fallo] = []
        public var tocados: [URL] = []
    }

    /// Deshace en orden inverso. Tampoco pisa nada: si el sitio original está ocupado, se detiene y lo dice.
    public func deshacer(_ pasos: [Paso]) -> Vuelta {
        var v = Vuelta()
        for (i, p) in pasos.enumerated().reversed() {
            do {
                switch p {
                case let .movido(de, a, id):
                    try permitir(de); try permitir(a)
                    try comprobar(a, id)
                    try renombrarPrimitivo(a, de)
                    v.inversos.append(.movido(de: a, a: de, id: Disco.identidad(de)))
                    v.tocados.append(de)
                case let .creado(u, id):
                    try permitir(u)
                    try comprobar(u, id)
                    let t = try papelera.enviar(u)
                    v.inversos.append(.papelera(original: u, enPapelera: t, id: id))
                case let .papelera(original, t, id):
                    try permitir(original)
                    try comprobar(t, id)
                    try Disco.renombrar(t, original)
                    v.inversos.append(.creado(original, id: Disco.identidad(original)))
                    v.tocados.append(original)
                }
            } catch {
                let u: URL
                switch p { case let .movido(de, _, _): u = de; case let .creado(x, _): u = x; case let .papelera(o, _, _): u = o }
                v.fallos.append(Fallo(url: u, error: Self.aError(error)))
                v.pendientes = Array(pasos[0...i])
                break
            }
        }
        return v
    }

    func comprobar(_ u: URL, _ id: UInt64?) throws {
        guard Disco.existe(u) else { throw ErrorArchivos(errno: ENOENT) }
        if let id, let ahora = Disco.identidad(u), ahora != id { throw ErrorArchivos("El elemento cambió desde entonces y no se toca.") }
    }

    // MARK: Comprimir y descomprimir

    public static func esComprimido(_ u: URL) -> Bool {
        let n = u.lastPathComponent.lowercased()
        return [".zip", ".tar", ".tgz", ".tar.gz", ".tbz", ".tar.bz2", ".txz", ".tar.xz", ".7z"].contains { n.hasSuffix($0) }
    }

    /// Crea un .zip en la misma carpeta, sin sustituir ninguno que ya exista.
    public func comprimir(_ urls: [URL], en carpeta: URL, trabajo t: Trabajo = Trabajo()) -> Resultado {
        var r = Resultado()
        let lista = Self.sinAnidados(urls)
        guard let primero = lista.first else { return r }
        let nombre = lista.count == 1 ? primero.lastPathComponent + ".zip" : "Archivo.zip"
        let tmp = Disco.temporal(en: carpeta), etapa = Disco.temporal(en: carpeta)
        defer { Disco.limpiarTemporal(tmp); Disco.limpiarTemporal(etapa) }
        do {
            for u in lista { try permitir(u) }
            try permitir(tmp)
            var total: Int64 = 0
            for u in lista { total += Int64(max(1, Listado.tamanoTotal(u, seguir: { !t.cancelado }).elementos)) }
            t.total(total)
            t.actual(nombre)
            var args = ["-c", "-k", "--sequesterRsrc", "-V"]
            if lista.count == 1 {
                args += ["--keepParent", primero.path]
            } else {
                // ditto solo admite un origen: se reúnen en una carpeta temporal (en APFS son clones, sin gastar espacio).
                guard mkdir(etapa.path, 0o700) == 0 else { throw ErrorArchivos(errno: errno) }
                let mudo = Trabajo()
                for u in lista {
                    if t.cancelado { throw Cancelado() }
                    var d = etapa.hijo(u.lastPathComponent)
                    if Disco.existe(d) { d = Self.nombreLibre(d) }
                    try copiarArbol(u, d, raiz: true, mudo)
                }
                args.append(etapa.path)
            }
            args.append(tmp.path)
            try correr("/usr/bin/ditto", args, t)
            let d = carpeta.hijo(nombre)
            let final = try colocar(tmp, Disco.existe(d) ? Self.nombreLibre(d) : d, libre: true, reemplazar: false, copia: false, &r)
            r.pasos.append(.creado(final, id: Disco.identidad(final)))
            r.finales = [final]
        } catch is Cancelado { r.cancelado = true } catch { r.fallos = [Fallo(url: primero, error: Self.aError(error))] }
        return r
    }

    public func descomprimir(_ archivo: URL, trabajo t: Trabajo = Trabajo()) -> Resultado {
        var r = Resultado()
        let carpeta = archivo.deletingLastPathComponent()
        let tmp = Disco.temporal(en: carpeta)
        defer { Disco.limpiarTemporal(tmp) }
        do {
            try permitir(archivo)
            guard mkdir(tmp.path, 0o700) == 0 else { throw ErrorArchivos(errno: errno) }
            t.actual(archivo.lastPathComponent)
            let n = try correr("/usr/bin/tar", ["-tf", archivo.path], t, contar: false)
            t.total(Int64(max(1, n)))
            // Sin -P, tar rechaza rutas absolutas, «..» y escribir a través de enlaces.
            try correr("/usr/bin/tar", ["-xvf", archivo.path, "-C", tmp.path], t)
            try propagarCuarentena(archivo, tmp)
            let basura = tmp.hijo("__MACOSX")
            var dentro = try Disco.hijos(tmp)
            if dentro.count > 1, dentro.contains("__MACOSX") {
                let x = Disco.temporal(en: tmp)
                try Disco.renombrar(basura, x)
                Disco.limpiarTemporal(x)
                dentro.removeAll { $0 == "__MACOSX" }
            }
            guard !dentro.isEmpty else { throw ErrorArchivos("El archivo comprimido está vacío.") }
            let origen: URL, destino: URL
            // Un elemento oculto suelto pasaría inadvertido (y en la carpeta personal podría ser un ajuste de la terminal): va en una carpeta.
            if dentro.count == 1, !dentro[0].hasPrefix(".") {
                origen = tmp.hijo(dentro[0]); destino = carpeta.hijo(dentro[0])
            } else {
                var base = archivo.deletingPathExtension().lastPathComponent
                if base.lowercased().hasSuffix(".tar") { base = String(base.dropLast(4)) }
                origen = tmp; destino = carpeta.hijo(base)
                chmod(tmp.path, 0o755)
            }
            // Una carpeta de solo lectura no se deja mover: se le devuelve su modo ya en su sitio.
            let modo = Disco.info(origen).flatMap { Disco.esDir($0) && $0.st_mode & 0o200 == 0 ? $0.st_mode & 0o7777 : nil }
            if modo != nil { chmod(origen.path, 0o700) }
            let final = try colocar(origen, Disco.existe(destino) ? Self.nombreLibre(destino) : destino, libre: true, reemplazar: false, copia: false, &r)
            if let modo { chmod(final.path, modo) }
            r.pasos.append(.creado(final, id: Disco.identidad(final)))
            r.finales = [final]
        } catch is Cancelado { r.cancelado = true } catch { r.fallos = [Fallo(url: archivo, error: Self.aError(error))] }
        return r
    }

    /// Lo extraído de una descarga conserva el aviso de seguridad de macOS. Si algo no se puede marcar, no se entrega nada.
    private func propagarCuarentena(_ de: URL, _ a: URL) throws {
        let k = "com.apple.quarantine"
        let n = getxattr(de.path, k, nil, 0, 0, 0)
        guard n > 0 else { return }
        var b = [UInt8](repeating: 0, count: n)
        guard getxattr(de.path, k, &b, n, 0, 0) == n else { return }
        func poner(_ u: URL) throws {
            guard let s = Disco.info(u) else { throw ErrorArchivos(errno: errno) }
            // Un enlace no se ejecuta: cuenta la marca de aquello a lo que apunta.
            if s.st_mode & S_IFMT == S_IFLNK { setxattr(u.path, k, b, n, 0, XATTR_NOFOLLOW); return }
            // Lo de solo lectura no admite la marca: se abre un momento y se deja como estaba.
            let modo = s.st_mode & 0o7777, hace: mode_t = Disco.esDir(s) ? 0o700 : 0o600, cerrado = modo & hace != hace
            if cerrado { chmod(u.path, modo | hace) }
            defer { if cerrado { chmod(u.path, modo) } }
            if setxattr(u.path, k, b, n, 0, XATTR_NOFOLLOW) != 0 {
                // El archivo puede traer una regla (ACL) o un bloqueo que lo impida.
                lchflags(u.path, 0)
                if let acl = acl_init(0) { acl_set_file(u.path, ACL_TYPE_EXTENDED, acl); acl_free(UnsafeMutableRawPointer(acl)) }
                guard setxattr(u.path, k, b, n, 0, XATTR_NOFOLLOW) == 0 else { throw ErrorArchivos("No se pudo conservar el aviso de seguridad de la descarga, así que no se ha extraído.") }
            }
            if Disco.esDir(s) { for h in try Disco.hijos(u) { try poner(u.hijo(h)) } }
        }
        for h in try Disco.hijos(a) { try poner(a.hijo(h)) }
    }

    /// Ejecuta una herramienta del sistema, cuenta las líneas de su salida como progreso y atiende la cancelación.
    @discardableResult
    private func correr(_ ruta: String, _ args: [String], _ t: Trabajo, contar: Bool = true) throws -> Int {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: ruta)
        p.arguments = args
        p.environment = ["LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"]
        p.standardInput = FileHandle.nullDevice
        let tubo = Pipe()
        p.standardOutput = tubo
        p.standardError = tubo
        try p.run()
        t.asignar(p)
        defer { t.asignar(nil) }
        if t.cancelado { p.terminate() }
        var lineas = 0
        var ultimas = Data()
        while true {
            let d = tubo.fileHandleForReading.availableData
            if d.isEmpty { break }
            let n = d.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
            lineas += n
            if contar { t.sumar(Int64(n)) }
            ultimas = (ultimas + d).suffix(2000)
        }
        p.waitUntilExit()
        if t.cancelado { throw Cancelado() }
        guard p.terminationStatus == 0 else {
            let s = String(decoding: ultimas, as: UTF8.self).lowercased()
            if s.contains("no space left") { throw ErrorArchivos(errno: ENOSPC) }
            if s.contains("permission denied") || s.contains("not permitted") { throw ErrorArchivos(errno: EACCES) }
            if s.contains("passphrase") || s.contains("password") { throw ErrorArchivos("El archivo está protegido con contraseña y no se puede abrir aquí.") }
            throw ErrorArchivos(contar && ruta.hasSuffix("ditto") ? "No se pudo comprimir." : "El archivo comprimido está dañado o contiene rutas no permitidas.")
        }
        return lineas
    }
}
