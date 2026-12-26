import AppKit
import Nucleo
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32, _ a: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }
    static func par(_ claro: NSColor, _ oscuro: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? oscuro : claro }
    }
    var luminancia: Double {
        guard let c = usingColorSpace(.sRGB) else { return 0 }
        func f(_ x: CGFloat) -> Double { x <= 0.03928 ? Double(x) / 12.92 : pow((Double(x) + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(c.redComponent) + 0.7152 * f(c.greenComponent) + 0.0722 * f(c.blueComponent)
    }
}

enum Apariencia: String, CaseIterable {
    case sistema, claro, oscuro
    var titulo: String { ["sistema": "Sistema", "claro": "Claro", "oscuro": "Oscuro"][rawValue]! }
}

/// Colores y medidas comunes: cristal translúcido, esquinas redondeadas y borde fino de luz.
enum Tema {
    static let radio: CGFloat = 18
    static let texto = NSColor.par(NSColor(hex: 0x15161C), NSColor(hex: 0xF5F5F8))
    static let secundario = NSColor.par(NSColor(hex: 0x50525E), NSColor(hex: 0xB4B5C0))
    /// Velo sobre el cristal: opaco lo justo para que el texto se lea con cualquier fondo.
    static let velo = NSColor.par(NSColor(hex: 0xEDEEF4, 0.80), NSColor(hex: 0x101016, 0.74))
    static let tarjeta = NSColor.par(NSColor(hex: 0xFFFFFF, 0.62), NSColor(hex: 0xFFFFFF, 0.05))
    static let bordeAlto = NSColor.par(NSColor(hex: 0xFFFFFF, 0.95), NSColor(hex: 0xFFFFFF, 0.20))
    static let bordeBajo = NSColor.par(NSColor(hex: 0x000000, 0.10), NSColor(hex: 0xFFFFFF, 0.05))
    static let relleno = NSColor.par(NSColor(hex: 0x000000, 0.06), NSColor(hex: 0xFFFFFF, 0.08))
    static let encima = NSColor.par(NSColor(hex: 0x000000, 0.05), NSColor(hex: 0xFFFFFF, 0.07))
    static let linea = NSColor.par(NSColor(hex: 0x000000, 0.08), NSColor(hex: 0xFFFFFF, 0.07))

    static let acentos: [(String, UInt32)] = [("Azul", 0x5B67F8), ("Violeta", 0x8B5CF0), ("Rosa", 0xEE4699), ("Rojo", 0xEB5545), ("Naranja", 0xF0904C),
                                              ("Amarillo", 0xF6C945), ("Verde", 0x45B871), ("Turquesa", 0x3FB3AC), ("Cielo", 0x4FA9F5), ("Grafito", 0x7C7D88)]
    static var acento: NSColor { NSColor(hex: Ajustes.yo.acento) }
    /// Texto sobre el color de acento: blanco o casi negro, el que más contraste dé.
    static var sobreAcento: NSColor {
        let l = acento.luminancia
        return 1.05 / (l + 0.05) >= (l + 0.05) / 0.056 ? .white : NSColor(hex: 0x15161C)
    }
    static func redonda(_ t: CGFloat, _ w: NSFont.Weight = .medium) -> NSFont {
        let f = NSFont.systemFont(ofSize: t, weight: w)
        return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: t) } ?? f
    }
}

extension Notification.Name {
    static let ajustesCambiados = Notification.Name("MiArchivos.ajustes")
    static let favoritosCambiados = Notification.Name("MiArchivos.favoritos")
}

/// Preferencias del modo de pruebas: viven en memoria y no dejan rastro.
final class AlmacenEnMemoria: UserDefaults {
    private var d: [String: Any] = [:]
    override func object(forKey k: String) -> Any? { d[k] }
    override func string(forKey k: String) -> String? { d[k] as? String }
    override func bool(forKey k: String) -> Bool { d[k] as? Bool ?? false }
    override func array(forKey k: String) -> [Any]? { d[k] as? [Any] }
    override func stringArray(forKey k: String) -> [String]? { d[k] as? [String] }
    override func set(_ v: Any?, forKey k: String) { d[k] = v }
    override func set(_ v: Bool, forKey k: String) { d[k] = v }
    override func set(_ v: Int, forKey k: String) { d[k] = v }
    override func set(_ v: Double, forKey k: String) { d[k] = v }
}

/// Preferencias. En modo de pruebas usa el almacén en memoria.
final class Ajustes: ObservableObject {
    static let yo = Ajustes()
    static var almacen: UserDefaults = .standard

    @Published var apariencia = Apariencia(rawValue: almacen.string(forKey: "apariencia") ?? "") ?? .sistema { didSet { guardar("apariencia", apariencia.rawValue); aplicar() } }
    @Published var acento = UInt32(almacen.object(forKey: "acento") as? Int ?? 0x5B67F8) { didSet { guardar("acento", Int(acento)) } }
    /// Pintar las carpetas con el color de acento en vez del que tengan en el Mac.
    @Published var carpetasAcento = almacen.bool(forKey: "carpetasAcento") { didSet { guardar("carpetasAcento", carpetasAcento) } }
    @Published var ocultos = almacen.bool(forKey: "ocultos") { didSet { guardar("ocultos", ocultos) } }
    @Published var carpetasPrimero = almacen.object(forKey: "carpetasPrimero") as? Bool ?? true { didSet { guardar("carpetasPrimero", carpetasPrimero) } }
    @Published var icono = almacen.object(forKey: "icono") as? Double ?? 72 { didSet { guardar("icono", icono) } }
    @Published var verFavoritos = almacen.object(forKey: "verFavoritos") as? Bool ?? true { didSet { guardar("verFavoritos", verFavoritos) } }
    @Published var verDiscos = almacen.object(forKey: "verDiscos") as? Bool ?? true { didSet { guardar("verDiscos", verDiscos) } }
    @Published var verEtiquetas = almacen.object(forKey: "verEtiquetas") as? Bool ?? true { didSet { guardar("verEtiquetas", verEtiquetas) } }
    @Published var info = almacen.bool(forKey: "info") { didSet { guardar("info", info) } }
    /// Ancho elegido para el panel de vista previa.
    var anchoInfo: Double = almacen.object(forKey: "anchoInfo") as? Double ?? 280 { didSet { if anchoInfo != oldValue { Self.almacen.set(anchoInfo, forKey: "anchoInfo") } } }

    var favoritos: [URL] {
        get {
            if let g = Self.almacen.stringArray(forKey: "favoritos") { return g.map { URL(fileURLWithPath: $0) } }
            return Entorno.favoritosIniciales
        }
        set {
            Self.almacen.set(newValue.map(\.path), forKey: "favoritos")
            NotificationCenter.default.post(name: .favoritosCambiados, object: nil)
        }
    }

    /// Últimas carpetas visitadas, para el menú del icono.
    var recientes: [URL] { (Self.almacen.stringArray(forKey: "recientes") ?? []).map { URL(fileURLWithPath: $0) } }
    func anotarReciente(_ u: URL) {
        var r = Self.almacen.stringArray(forKey: "recientes") ?? []
        r.removeAll { $0 == u.path }
        r.insert(u.path, at: 0)
        Self.almacen.set(Array(r.prefix(10)), forKey: "recientes")
    }

    private func guardar(_ k: String, _ v: Any) {
        Self.almacen.set(v, forKey: k)
        NotificationCenter.default.post(name: .ajustesCambiados, object: k)
    }
    func aplicar() {
        NSApp.appearance = apariencia == .sistema ? nil : NSAppearance(named: apariencia == .claro ? .aqua : .darkAqua)
    }
}

/// Dónde trabaja la app. Con `--pruebas carpeta` no sale de esa carpeta y usa una Papelera falsa.
enum Entorno {
    static var raiz: URL?
    /// Nombre visible de la app: viene del archivo NOMBRE al empaquetar.
    static let nombre = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Vitral"
    static var captura = false
    static var pruebas: Bool { raiz != nil }
    static var inicio: URL { raiz ?? FileManager.default.homeDirectoryForCurrentUser }
    /// Carpeta privada de la app para el registro de la Papelera y los traslados.
    static let datos = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("es.miarchivos.app")
    static let registro = RegistroPapelera(archivo: pruebas ? nil : datos.appendingPathComponent("papelera.json"))
    static var motor: Motor = {
        let m = Motor(papelera: PapeleraAnotada(pruebas ? PapeleraDeCarpeta(raiz!.appendingPathComponent(".papelera")) : PapeleraSistema(), registro), raizPermitida: raiz)
        m.zonasBorrado = { zonasPapelera() + (pruebas ? [] : [datos]) }
        return m
    }()
    static func zonasPapelera() -> [URL] {
        if let raiz { return [raiz.appendingPathComponent(".papelera")] }
        let otros = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []).filter { $0.path != "/" }
        return [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")] + otros.map { $0.appendingPathComponent(".Trashes/\(getuid())") }
    }
    static func enPapelera(_ u: URL) -> Bool { let p = u.path; return zonasPapelera().contains { p.hasPrefix($0.path + "/") } }
    static let desinstalador: Desinstalador = {
        let h = FileManager.default.homeDirectoryForCurrentUser, r = raiz
        var l = Desinstalador.Lugares(apps: r.map { [$0.appendingPathComponent("Aplicaciones")] } ?? [URL(fileURLWithPath: "/Applications"), h.appendingPathComponent("Applications")],
                                      biblioteca: r?.appendingPathComponent("Biblioteca") ?? h.appendingPathComponent("Library"),
                                      bibliotecaMac: r?.appendingPathComponent("BibliotecaMac") ?? URL(fileURLWithPath: "/Library"),
                                      casks: r.map { [$0.appendingPathComponent("Caskroom")] } ?? ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"].map { URL(fileURLWithPath: $0) },
                                      idPropio: Bundle.main.bundleIdentifier ?? "es.miarchivos.app", urlPropia: Bundle.main.bundleURL)
        l.ultimoUso = { ficha($0, kMDItemLastUsedDate) as? Date }
        return Desinstalador(l)
    }()
    /// Dato que Spotlight ya tiene calculado.
    static func ficha(_ u: URL, _ k: CFString) -> Any? { MDItemCreate(nil, u.path as CFString).flatMap { MDItemCopyAttribute($0, k) } }

    static func permitida(_ u: URL) -> Bool {
        guard let raiz else { return true }
        let r = Vigilante.real(raiz.path), p = Vigilante.real(u.path)
        return p == r || p.hasPrefix(r + "/")
    }

    static var favoritosIniciales: [URL] {
        if let raiz { return ["Escritorio", "Documentos", "Descargas", "Fotos", "Proyectos"].map { raiz.appendingPathComponent($0) } }
        let fm = FileManager.default
        return [fm.homeDirectoryForCurrentUser] + [.desktopDirectory, .documentDirectory, .downloadsDirectory, .picturesDirectory, .musicDirectory, .moviesDirectory]
            .compactMap { fm.urls(for: $0, in: .userDomainMask).first } + [URL(fileURLWithPath: "/Applications")]
    }

    struct DiscoVisible { let url: URL; let nombre: String; let expulsable: Bool; let libre: Int64?; let total: Int64? }
    static func discos() -> [DiscoVisible] {
        if let raiz { return [DiscoVisible(url: raiz, nombre: "Disco de prueba", expulsable: false, libre: 193_000_000_000, total: 460_000_000_000)] }
        let k: [URLResourceKey] = [.volumeNameKey, .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: k, options: [.skipHiddenVolumes]) ?? []).map { u in
            let v = try? u.resourceValues(forKeys: Set(k))
            return DiscoVisible(url: u, nombre: v?.volumeName ?? u.lastPathComponent, expulsable: u.path != "/" && (v?.volumeIsEjectable == true || v?.volumeIsRemovable == true || v?.volumeIsInternal != true),
                                libre: v?.volumeAvailableCapacityForImportantUsage, total: v?.volumeTotalCapacity.map(Int64.init))
        }
    }

    static let coloresEtiqueta: [(String, UInt32)] = [("Rojo", 0xFF5B52), ("Naranja", 0xFF9F2E), ("Amarillo", 0xF7CE46), ("Verde", 0x4CC964), ("Azul", 0x3E8BFF), ("Morado", 0xB565E0), ("Gris", 0x98989F)]
    /// Nombres de las etiquetas del sistema, en su idioma. En pruebas, los estándar.
    static let etiquetas: [(String, NSColor)] = {
        if pruebas { return coloresEtiqueta.map { ($0.0, NSColor(hex: $0.1)) } }
        let n = NSWorkspace.shared.fileLabels, c = NSWorkspace.shared.fileLabelColors
        guard n.count == 8, c.count == 8 else { return coloresEtiqueta.map { ($0.0, NSColor(hex: $0.1)) } }
        // El sistema las da en su orden interno: gris, verde, morado, azul, amarillo, rojo, naranja.
        return [6, 7, 5, 2, 4, 3, 1].map { (n[$0], c[$0]) }
    }()
    static func colorEtiqueta(_ n: String) -> NSColor { etiquetas.first { $0.0 == n }?.1 ?? NSColor(hex: 0x98989F) }
}

enum Formato {
    static func ruta(_ u: URL) -> String {
        if let r = Entorno.raiz { return u.path.replacingOccurrences(of: r.path, with: "Disco de prueba") }
        return (u.path as NSString).abbreviatingWithTildeInPath
    }
    static func bytes(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
    static let corta: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "es"); f.dateFormat = "d MMM yyyy, H:mm"; return f
    }()
    static func fecha(_ d: Date) -> String { d == .distantPast ? "—" : corta.string(from: d) }
    static func duracion(_ s: Double) -> String { let t = Int(s.rounded()); return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60) }
    static func plural(_ n: Int, _ uno: String, _ varios: String) -> String { "\(n.formatted(.number.locale(Locale(identifier: "es")))) \(n == 1 ? uno : varios)" }
}
