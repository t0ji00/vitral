import Darwin
import Foundation
import Nucleo

/// Utilidades de prueba.
enum Banco {
    static var raiz: URL!
    static var montajes: [URL] = []
    static var bien = 0, mal = 0
    static var titulo = ""

    static func prueba(_ t: String, _ f: (Caja) throws -> Void) {
        titulo = t
        let antes = mal
        autoreleasepool {
            let c = Caja(raiz.appendingPathComponent(UUID().uuidString.prefix(8).description))
            do { try f(c) } catch { si(false, "error inesperado: \(error)") }
            si(c.temporales().isEmpty, "no quedan temporales: \(c.temporales())")
            limpiar(c.dir)
        }
        print(mal == antes ? "  OK    \(t)" : "  FALLO \(t)")
    }
    static func si(_ c: Bool, _ q: @autoclosure () -> String = "", linea: Int = #line) {
        if c { bien += 1 } else { mal += 1; print("     ✗ \(titulo) [línea \(linea)]: \(q())") }
    }
    /// Borra solo dentro de la carpeta de esta ejecución.
    static func limpiar(_ u: URL) {
        guard u.path.contains("/pruebas-\(getpid())") else { return }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/find"); p.arguments = [u.path, "-exec", "chflags", "-h", "nouchg", "{}", "+"]
        p.standardError = FileHandle.nullDevice; try? p.run(); p.waitUntilExit()
        let q = Process(); q.executableURL = URL(fileURLWithPath: "/bin/chmod"); q.arguments = ["-R", "u+rwx", u.path]
        q.standardError = FileHandle.nullDevice; try? q.run(); q.waitUntilExit()
        try? FileManager.default.removeItem(at: u)
    }
    @discardableResult static func orden(_ r: String, _ a: [String], en: URL? = nil) -> (Int32, String) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: r); p.arguments = a; p.currentDirectoryURL = en
        let t = Pipe(); p.standardOutput = t; p.standardError = t; p.standardInput = FileHandle.nullDevice
        try! p.run()
        let d = t.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        return (p.terminationStatus, String(decoding: d, as: UTF8.self))
    }
}

/// Carpeta propia de cada prueba, con su Papelera falsa y su motor.
final class Caja {
    let dir: URL
    let papelera: PapeleraDeCarpeta
    let motor: Motor
    var preguntas = 0
    init(_ d: URL) {
        dir = d
        try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        papelera = PapeleraDeCarpeta(d.appendingPathComponent(".papelera"))
        motor = Motor(papelera: papelera, raizPermitida: Banco.raiz)
        motor.otrasRaices = Banco.montajes
    }
    func u(_ p: String) -> URL { dir.appendingPathComponent(p) }
    @discardableResult func carpeta(_ p: String) -> URL { try! FileManager.default.createDirectory(at: u(p), withIntermediateDirectories: true); return u(p) }
    @discardableResult func archivo(_ p: String, _ s: String = "hola") -> URL {
        carpeta((p as NSString).deletingLastPathComponent); try! Data(s.utf8).write(to: u(p)); return u(p)
    }
    @discardableResult func grande(_ p: String, _ mb: Int) -> URL {
        carpeta((p as NSString).deletingLastPathComponent)
        var x = UInt64(mb) &* 7919 &+ 1
        var d = Data(capacity: mb << 20)
        for _ in 0..<(mb << 17) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; withUnsafeBytes(of: x) { d.append(contentsOf: $0) } }
        try! d.write(to: u(p)); return u(p)
    }
    func lee(_ p: String) -> String? { (try? Data(contentsOf: u(p))).map { String(decoding: $0, as: UTF8.self) } }
    func hay(_ p: String) -> Bool { Disco.existe(u(p)) }
    func nombres(_ p: String) -> Set<String> { Set((try? Disco.hijos(u(p))) ?? []) }
    func responde(_ d: Decision...) -> Motor.Resolver { var i = 0; return { [unowned self] _ in self.preguntas += 1; defer { i += 1 }; return d[min(i, d.count - 1)] } }
    var nunca: Motor.Resolver { { _ in Banco.si(false, "no debía preguntar"); return .cancelar } }

    /// Huella de un árbol: tipos, permisos, enlaces y contenido, sin seguir enlaces.
    func huella(_ x: URL, permisos: Bool = true) -> String {
        guard let s = Disco.info(x) else { return "nada" }
        let m = permisos ? String(s.st_mode & 0o777, radix: 8) : ""
        switch s.st_mode & S_IFMT {
        case S_IFDIR: return "d\(m){" + ((try? Disco.hijos(x)) ?? ["ilegible"]).filter { !$0.hasPrefix("._") }.sorted().map { "\($0):" + huella(x.appendingPathComponent($0), permisos: permisos) }.joined(separator: ",") + "}"
        case S_IFLNK: return "l→" + ((try? FileManager.default.destinationOfSymbolicLink(atPath: x.path)) ?? "?")
        default: return "f\(m)#\((try? Data(contentsOf: x))?.reduce(UInt64(5381)) { ($0 &* 33) ^ UInt64($1) } ?? 0)/\(s.st_size)"
        }
    }
    func todo() -> String { huella(dir) }
    func temporales() -> [String] {
        (FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).map(\.lastPathComponent).filter { $0.hasPrefix(".miarchivos-tmp-") }
    }
}
