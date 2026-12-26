import Darwin
import Foundation

extension URL {
    /// Añade un nombre conservando sus bytes. `appendingPathComponent` descompone las tildes («é» → «e» + acento) y la copia
    /// dejaría de llamarse exactamente igual que el original.
    public func hijo(_ n: String) -> URL {
        var s = absoluteString
        if !s.hasSuffix("/") { s += "/" }
        for b in n.utf8 {
            switch b {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2D, 0x2E, 0x5F, 0x7E: s.unicodeScalars.append(UnicodeScalar(b))
            default: s += "%" + (b < 16 ? "0" : "") + String(b, radix: 16, uppercase: true)
            }
        }
        // «.» y «..» se resolverían como ruta; ningún llamador los usa como nombre.
        return URL(string: s) ?? appendingPathComponent(n)
    }
}

/// Primitivas del sistema. Ninguna sobrescribe: renombrar falla si el destino existe.
public enum Disco {
    public static func info(_ u: URL) -> stat? {
        var s = stat()
        return lstat(u.path, &s) == 0 ? s : nil
    }
    public static func existe(_ u: URL) -> Bool { info(u) != nil }
    public static func volumen(_ u: URL) -> Int32? { info(u)?.st_dev }
    static func esDir(_ s: stat) -> Bool { s.st_mode & S_IFMT == S_IFDIR }
    static func mismo(_ a: stat, _ b: stat) -> Bool { a.st_dev == b.st_dev && a.st_ino == b.st_ino }

    /// Identidad del archivo, solo en formatos que la conservan al renombrar.
    public static func identidad(_ u: URL) -> UInt64? {
        var f = statfs()
        guard let s = info(u), statfs(u.deletingLastPathComponent().path, &f) == 0 else { return nil }
        let tipo = withUnsafePointer(to: &f.f_fstypename) { $0.withMemoryRebound(to: CChar.self, capacity: 16) { String(cString: $0) } }
        return tipo == "apfs" || tipo == "hfs" ? UInt64(s.st_ino) : nil
    }

    /// Renombra de forma atómica sin pisar nunca lo que haya en el destino.
    public static func renombrar(_ a: URL, _ b: URL) throws {
        if renamex_np(a.path, b.path, UInt32(RENAME_EXCL)) == 0 { return }
        let e = errno
        if e == ENOTSUP || e == EINVAL {
            // Formatos sin renombrado exclusivo (algunos discos de red o exFAT): se comprueba justo antes.
            if existe(b) { throw ErrorArchivos(errno: EEXIST) }
            if rename(a.path, b.path) == 0 { return }
            throw ErrorArchivos(errno: errno)
        }
        throw ErrorArchivos(errno: e)
    }

    public static func hijos(_ u: URL) throws -> [String] {
        guard let d = opendir(u.path) else { throw ErrorArchivos(errno: errno) }
        defer { closedir(d) }
        var r: [String] = []
        errno = 0
        while let e = readdir(d) {
            let n = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }
            if n != ".", n != ".." { r.append(n) }
            errno = 0
        }
        if errno != 0 { throw ErrorArchivos(errno: errno) }
        return r
    }

    /// ¿`dentro` está en `carpeta` o es ella misma? Compara identidades subiendo por la ruta, no textos.
    static func contiene(_ carpeta: stat, _ dentro: URL) -> Bool {
        var p = Vigilante.real(dentro.path)
        while true {
            var s = stat()
            if lstat(p, &s) == 0, mismo(s, carpeta) { return true }
            if p == "/" || p.isEmpty { return false }
            p = (p as NSString).deletingLastPathComponent
        }
    }

    static func enlace(_ u: URL) -> String? {
        var buf = [CChar](repeating: 0, count: 4097)
        let n = readlink(u.path, &buf, 4096)
        guard n >= 0 else { return nil }
        return String(decoding: buf[0..<n].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// Borra una copia temporal hecha por la propia app. Se niega con cualquier otro nombre.
    static func limpiarTemporal(_ u: URL) {
        guard u.lastPathComponent.hasPrefix(prefijoTemporal) else { return }
        func quitar(_ x: URL) {
            guard let s = info(x) else { return }
            lchflags(x.path, 0)
            if esDir(s) {
                if let acl = acl_init(0) { acl_set_file(x.path, ACL_TYPE_EXTENDED, acl); acl_free(UnsafeMutableRawPointer(acl)) }
                chmod(x.path, 0o700)
                for h in (try? hijos(x)) ?? [] { quitar(x.hijo(h)) }
                rmdir(x.path)
            } else {
                unlink(x.path)
            }
        }
        quitar(u)
    }
    static let prefijoTemporal = ".miarchivos-tmp-"
    static func temporal(en dir: URL) -> URL { dir.hijo(prefijoTemporal + UUID().uuidString.prefix(8)) }

    /// Compara dos árboles por completo: tipos, tamaños, enlaces y contenido byte a byte.
    static func iguales(_ a: URL, _ b: URL, _ t: Trabajo) throws -> Bool {
        guard let x = info(a), let y = info(b), x.st_mode & S_IFMT == y.st_mode & S_IFMT else { return false }
        if t.cancelado { throw Cancelado() }
        switch x.st_mode & S_IFMT {
        case S_IFDIR:
            for h in try hijos(a) where try !iguales(a.hijo(h), b.hijo(h), t) { return false }
            return true
        case S_IFLNK: return enlace(a) == enlace(b)
        case S_IFREG:
            guard x.st_size == y.st_size else { return false }
            let fa = open(a.path, O_RDONLY | O_NOFOLLOW), fb = open(b.path, O_RDONLY | O_NOFOLLOW)
            defer { if fa >= 0 { close(fa) }; if fb >= 0 { close(fb) } }
            guard fa >= 0, fb >= 0 else { throw ErrorArchivos(errno: errno) }
            // Se relee del disco, no de la memoria intermedia.
            _ = fcntl(fb, F_NOCACHE, 1)
            let n = 1 << 20
            let pa = UnsafeMutableRawPointer.allocate(byteCount: n, alignment: 4096), pb = UnsafeMutableRawPointer.allocate(byteCount: n, alignment: 4096)
            defer { pa.deallocate(); pb.deallocate() }
            var pos: off_t = 0
            while pos < x.st_size {
                if t.cancelado { throw Cancelado() }
                let ra = pread(fa, pa, n, pos), rb = pread(fb, pb, n, pos)
                if ra < 0 || rb < 0 { throw ErrorArchivos(errno: errno) }
                if ra != rb || ra == 0 || memcmp(pa, pb, ra) != 0 { return false }
                pos += off_t(ra)
            }
            return true
        default: return false
        }
    }
}

struct Cancelado: Error {}
