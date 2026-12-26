import Darwin
import Foundation
import Security

public struct AppInstalada: Hashable {
    public let url: URL
    public let nombre: String
    public let id: String?
    public let version: String
    public let ultimoUso: Date?
    public let appStore: Bool
    /// Nombre del «cask» si la instaló Homebrew.
    public let cask: String?
    /// Motivo por el que no se puede desinstalar desde aquí.
    public let bloqueo: String?
    public let avisos: [String]
    public let inodo: UInt64?
    /// Identificadores de las extensiones que lleva dentro.
    let internos: [String]
    public static func == (a: Self, b: Self) -> Bool { a.url == b.url }
    public func hash(into h: inout Hasher) { h.combine(url) }
    public var procedencia: String { appStore ? "App Store" : cask != nil ? "Homebrew" : "" }
}

/// Archivo que una app dejó en Biblioteca.
public struct Resto: Hashable {
    public let url: URL
    public let clase: String
    /// nil: macOS protege su contenido y mirarlo haría saltar un aviso.
    public let tamano: Int64?
    /// Coincide por identificador exacto y nadie más lo usa.
    public let segura: Bool
    public let motivo: String
    public let inodo: UInt64?
    public static func == (a: Self, b: Self) -> Bool { a.url == b.url }
    public func hash(into h: inout Hasher) { h.combine(url) }
}

/// Busca apps y lo que dejaron. Solo lee; quien mueve es `Motor.desinstalar`.
public final class Desinstalador {
    public struct Lugares {
        public var apps: [URL], biblioteca: URL, bibliotecaMac: URL, casks: [URL]
        public var idPropio: String, urlPropia: URL?
        /// Grupos y equipo con los que está firmada una app.
        public var firma: (URL) -> (grupos: [String], equipo: String?) = Desinstalador.leerFirma
        public var ultimoUso: (URL) -> Date? = { _ in nil }
        public init(apps: [URL], biblioteca: URL, bibliotecaMac: URL, casks: [URL], idPropio: String, urlPropia: URL?) {
            self.apps = apps; self.biblioteca = biblioteca; self.bibliotecaMac = bibliotecaMac; self.casks = casks; self.idPropio = idPropio; self.urlPropia = urlPropia
        }
    }
    static let zonas = ["Application Support", "Caches", "Preferences", "Preferences/ByHost", "Containers", "Group Containers", "Logs", "Saved Application State", "LaunchAgents"]
    static let clases = ["Application Support": "Datos de la app", "Caches": "Caché", "Preferences": "Preferencias", "Preferences/ByHost": "Preferencias", "Containers": "Contenedor con sus datos", "Group Containers": "Datos compartidos", "Logs": "Registros", "Saved Application State": "Ventanas guardadas", "LaunchAgents": "Arranque automático"]
    public let l: Lugares
    public init(_ l: Lugares) { self.l = l }

    static func plist(_ u: URL) -> [String: Any]? {
        guard let d = try? Data(contentsOf: u) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any]
    }

    // MARK: Apps
    public func instaladas() -> [AppInstalada] {
        var r: [AppInstalada] = [], vistas = Set<String>()
        let brew = casks()
        func mirar(_ d: URL, _ nivel: Int) {
            for h in ((try? Disco.hijos(d)) ?? []).sorted() where !h.hasPrefix(".") {
                let u = d.hijo(h)
                if h.lowercased().hasSuffix(".app") {
                    if vistas.insert(u.path).inserted, let a = autoreleasepool(invoking: { app(u, brew) }) { r.append(a) }
                } else if nivel < 1, let s = Disco.info(u), Disco.esDir(s) { mirar(u, nivel + 1) }
            }
        }
        l.apps.forEach { mirar($0, 0) }
        return r.sorted { $0.nombre.localizedStandardCompare($1.nombre) == .orderedAscending }
    }
    public func app(_ u: URL) -> AppInstalada? { app(u, casks()) }

    private func app(_ u: URL, _ brew: [String: String]) -> AppInstalada? {
        guard let s = Disco.info(u) else { return nil }
        let enlace = s.st_mode & S_IFMT == S_IFLNK, real = Vigilante.real(u.path)
        guard let i = Self.plist(u.hijo("Contents").hijo("Info.plist")) ?? (enlace ? [:] : nil) else { return nil }
        let id = (i["CFBundleIdentifier"] as? String).flatMap { $0.isEmpty || $0.contains("/") || $0.hasPrefix(".") ? nil : $0 }
        let c = u.hijo("Contents"), dentro = { (p: String) in (try? Disco.hijos(c.appendingPathComponent(p))) ?? [] }
        let recibo = Disco.existe(c.appendingPathComponent("_MASReceipt/receipt"))
        let cask = brew[real] ?? brew[u.path]
        var bloqueo: String?, avisos: [String] = []
        let ayudas = ((i["SMPrivilegedExecutables"] as? [String: Any])?.keys).map { $0.filter { Disco.existe(l.bibliotecaMac.appendingPathComponent("PrivilegedHelperTools/\($0)")) } } ?? []
        let delMac = ["LaunchDaemons", "LaunchAgents"].flatMap { z in ((try? Disco.hijos(l.bibliotecaMac.hijo(z))) ?? []).filter { n in id.map { n == $0 + ".plist" || n.hasPrefix($0 + ".") } ?? false } }
        if u.path == l.urlPropia?.path || id == l.idPropio { bloqueo = "Es la app que estás usando." }
        else if real.hasPrefix("/System/") || s.st_flags & 0x80000 != 0 || (id?.hasPrefix("com.apple.") == true && !recibo) { bloqueo = "Es parte de macOS." }
        else if enlace { bloqueo = "Es un enlace a una app que está en otro lugar." }
        else if !dentro("Library/SystemExtensions").isEmpty { bloqueo = "Tiene una extensión del sistema. Usa el desinstalador de su fabricante o elimínala desde Finder, para que macOS la retire bien." }
        else if access(u.path, W_OK) != 0 || access(u.deletingLastPathComponent().path, W_OK) != 0 { bloqueo = "Necesita permisos de administrador. Elimínala desde Finder." }
        if !ayudas.isEmpty || !delMac.isEmpty { avisos.append("Instaló componentes para todo el Mac que piden permisos de administrador. No se tocarán: \((Array(ayudas) + delMac).sorted().joined(separator: ", ")).") }
        if let d = desinstaladorPropio(u) { avisos.append("Trae su propio desinstalador («\(d)»). Es mejor usarlo, porque sabe todo lo que instaló.") }
        if recibo { avisos.append("Viene de la App Store: podrás volver a descargarla con tu cuenta.") }
        if let cask { avisos.append("La instaló Homebrew. Para que no la siga dando por instalada, usa en Terminal: brew uninstall --cask \(cask)") }
        let internos = ["PlugIns", "Extensions"].flatMap { z in dentro(z).filter { $0.hasSuffix(".appex") }.compactMap { Self.plist(c.hijo(z).hijo($0).appendingPathComponent("Contents/Info.plist"))?["CFBundleIdentifier"] as? String } }
        return AppInstalada(url: u, nombre: String(u.lastPathComponent.dropLast(4)), id: id, version: i["CFBundleShortVersionString"] as? String ?? i["CFBundleVersion"] as? String ?? "", ultimoUso: l.ultimoUso(u),
                            appStore: recibo, cask: cask, bloqueo: bloqueo, avisos: avisos, inodo: Disco.identidad(u), internos: internos)
    }
    private func desinstaladorPropio(_ u: URL) -> String? {
        func es(_ n: String) -> Bool { let m = n.lowercased(); return m.contains("uninstall") || m.contains("desinstal") }
        for p in ["MacOS", "Resources", "SharedSupport"] {
            if let n = ((try? Disco.hijos(u.hijo("Contents").hijo(p))) ?? []).first(where: { es($0) && [".app", ".sh", ".command", ".pkg", ""].contains((($0 as NSString).pathExtension.isEmpty ? "" : "." + ($0 as NSString).pathExtension.lowercased())) }) { return n }
        }
        // En la carpeta propia de la app («Acme/Acme.app» y «Acme/Uninstall Acme.app»), no en Aplicaciones.
        let padre = u.deletingLastPathComponent()
        guard !l.apps.contains(where: { $0.path == padre.path }) else { return nil }
        return ((try? Disco.hijos(padre)) ?? []).first { es($0) && $0 != u.lastPathComponent }
    }
    /// Homebrew deja en Caskroom/NOMBRE/VERSIÓN un enlace a la app que instaló.
    private func casks() -> [String: String] {
        var r: [String: String] = [:]
        for c in l.casks { for t in (try? Disco.hijos(c)) ?? [] where !t.hasPrefix(".") { for v in (try? Disco.hijos(c.hijo(t))) ?? [] where !v.hasPrefix(".") {
            for a in (try? Disco.hijos(c.hijo(t).hijo(v))) ?? [] where a.hasSuffix(".app") { r[Vigilante.real(c.hijo(t).hijo(v).hijo(a).path)] = t }
        } } }
        return r
    }
    public static func leerFirma(_ u: URL) -> (grupos: [String], equipo: String?) {
        var c: SecStaticCode?, d: CFDictionary?
        guard SecStaticCodeCreateWithPath(u as CFURL, [], &c) == errSecSuccess, let c,
              SecCodeCopySigningInformation(c, SecCSFlags(rawValue: kSecCSSigningInformation), &d) == errSecSuccess, let i = d as? [String: Any] else { return ([], nil) }
        let e = i[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        return (e?["com.apple.security.application-groups"] as? [String] ?? [], i[kSecCodeInfoTeamIdentifier as String] as? String)
    }

    // MARK: Restos
    /// Lo que la app dejó en Biblioteca. Solo salen como seguras las coincidencias exactas de identificador que nadie más usa.
    public func restos(_ a: AppInstalada, entre todas: [AppInstalada], seguir: () -> Bool = { true }) -> [Resto] {
        let otras = todas.filter { $0.url.path != a.url.path }
        let otraCopia = a.id != nil && otras.contains { $0.id == a.id }
        let exactos = Set([a.id].compactMap { $0 }), internos = Set(a.internos)
        let ajenos = otras.compactMap(\.id).filter { $0 != a.id }
        let nombres = Set([a.nombre, Self.plist(a.url.appendingPathComponent("Contents/Info.plist"))?["CFBundleName"] as? String ?? ""].filter { $0.count > 1 }.map { $0.lowercased() })
        let partes = a.id?.split(separator: ".").map(String.init) ?? []
        let fabricante = partes.count >= 3 ? partes[1].lowercased() : nil
        let firma = l.firma(a.url)
        lazy var gruposAjenos = Dictionary(otras.flatMap { o in l.firma(o.url).grupos.map { ($0, o.nombre) } }, uniquingKeysWith: { x, _ in x })
        /// ¿Es de otra app instalada, o de algo suyo? Gana el identificador más largo.
        func deOtra(_ n: String) -> Bool { ajenos.contains { o in (n == o || n.hasPrefix(o + ".")) && !(a.id?.hasPrefix(o + ".") == true && (n == a.id || n.hasPrefix(a.id! + "."))) } }

        var r: [Resto] = []
        for z in Self.zonas {
            if !seguir() { return [] }
            let d = l.biblioteca.appendingPathComponent(z)
            // Una carpeta de Biblioteca que en realidad apunta a otro lugar no se recorre.
            guard Vigilante.real(d.path) == Vigilante.real(l.biblioteca.path) + "/" + z else { continue }
            for n in ((try? Disco.hijos(d)) ?? []).sorted() {
                let u = d.hijo(n)
                guard let s = Disco.info(u) else { continue }
                // Nombre sin la terminación que añade cada carpeta.
                var base = n
                switch z {
                case "Preferences", "LaunchAgents": guard n.hasSuffix(".plist") else { continue }; base = String(n.dropLast(6))
                case "Preferences/ByHost":
                    guard n.hasSuffix(".plist") else { continue }; base = String(n.dropLast(6))
                    if let p = base.lastIndex(of: "."), base[base.index(after: p)...].count == 36 { base = String(base[..<p]) }
                case "Saved Application State": if n.hasSuffix(".savedState") { base = String(n.dropLast(11)) }
                default: break
                }
                var segura = false, motivo: String?
                if z == "Group Containers" {
                    // «group.id» y «EQUIPO.id» llevan el identificador; el resto solo se sabe por la firma.
                    let suyo = a.id.map { n == "group." + $0 || (firma.equipo != nil && n == firma.equipo! + "." + $0) } ?? false
                    guard suyo || firma.grupos.contains(n) else { continue }
                    if let o = gruposAjenos[n] { motivo = "También lo usa «\(o)»." }
                    else if suyo { segura = true; motivo = "Coincide con su identificador." }
                    else { motivo = "Grupo del mismo fabricante: otra app suya podría usarlo." }
                } else if exactos.contains(base) { segura = true; motivo = "Coincide con su identificador." }
                else if internos.contains(base) { segura = true; motivo = "Es de una extensión que va dentro de la app." }
                else if deOtra(base) { continue }
                else if let id = a.id, base.lowercased() == id.lowercased() { motivo = "Casi igual a su identificador: cambian las mayúsculas." }
                else if let id = a.id, base.hasPrefix(id + ".") { motivo = "Empieza como su identificador, pero podría ser de otra app." }
                else if z == "LaunchAgents", arranca(u, a.url) { motivo = "Arranca algo de dentro de esta app, pero tiene otro identificador." }
                else if ["Application Support", "Caches", "Logs"].contains(z), nombres.contains(base.lowercased()) { motivo = "Solo coincide el nombre: podría ser de otra app." }
                else if ["Application Support", "Caches", "Logs"].contains(z), base.lowercased() == fabricante { motivo = "Carpeta del fabricante: pueden usarla otras apps suyas." }
                guard var m = motivo else { continue }
                if segura, otraCopia { segura = false; m = "Hay otra copia de esta app que también lo usa." }
                let enlace = s.st_mode & S_IFMT == S_IFLNK
                if enlace { segura = false; m = "Es un enlace a otro lugar. Si lo marcas se retira el enlace, no lo que hay al otro lado." }
                let protegida = z == "Containers" || z == "Group Containers"
                r.append(Resto(url: u, clase: Self.clases[z]!, tamano: protegida ? nil : Listado.tamanoTotal(u, seguir: seguir).bytes, segura: segura, motivo: m, inodo: Disco.identidad(u)))
            }
        }
        return r.filter(\.segura) + r.filter { !$0.segura }
    }
    private func arranca(_ u: URL, _ app: URL) -> Bool {
        guard let p = Self.plist(u) else { return false }
        return ([p["Program"] as? String] + [(p["ProgramArguments"] as? [String])?.first]).compactMap { $0 }.contains { $0.hasPrefix(app.path + "/") }
    }
}
