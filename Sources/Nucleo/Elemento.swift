import Foundation
import UniformTypeIdentifiers

/// Un archivo, carpeta, paquete o enlace tal como se ve en una carpeta.
public final class Elemento: Hashable {
    public let url: URL
    /// Nombre real en disco.
    public let nombre: String
    /// Nombre que se enseña (las carpetas del sistema salen traducidas; «:» se ve como «/», igual que en Finder).
    public let visible: String
    public let esCarpeta: Bool
    public let esPaquete: Bool
    public let esEnlace: Bool
    public let oculto: Bool
    /// Contenido que solo está en la nube: no se piden miniaturas para no provocar la descarga.
    public let soloNube: Bool
    public let tamano: Int64
    public let modificado: Date
    public let creado: Date

    static let claves: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isHiddenKey, .fileSizeKey,
                                           .contentModificationDateKey, .creationDateKey]
    static let conjunto = Set(claves)

    /// Marca SF_DATALESS: el sistema tiene la ficha del archivo pero no su contenido.
    public static func sinDatos(_ f: UInt32) -> Bool { f & 0x4000_0000 != 0 }
    /// Para las pruebas: hace pasar archivos normales por archivos que solo están en la nube.
    public static var simularNube: ((URL) -> Bool)?

    public init(url: URL) {
        self.url = url
        nombre = url.lastPathComponent
        let v = try? url.resourceValues(forKeys: Self.conjunto)
        let dir = v?.isDirectory ?? false
        esPaquete = dir && (v?.isPackage ?? false)
        esCarpeta = dir && !esPaquete
        esEnlace = v?.isSymbolicLink ?? false
        oculto = v?.isHidden ?? nombre.hasPrefix(".")
        tamano = Int64(v?.fileSize ?? 0)
        modificado = v?.contentModificationDate ?? .distantPast
        creado = v?.creationDate ?? .distantPast
        var st = stat()
        soloNube = Self.simularNube?(url) ?? (tamano > 0 && lstat(url.path, &st) == 0 && Self.sinDatos(st.st_flags))
        let propio = nombre.replacingOccurrences(of: ":", with: "/")
        visible = dir ? ((try? url.resourceValues(forKeys: [.localizedNameKey]))?.localizedName ?? propio) : propio
    }

    /// Descripción del tipo («Imagen JPEG»). Se calcula al pedirla.
    public lazy var tipo: String = {
        if esEnlace { return "Enlace simbólico" }
        if esCarpeta { return "Carpeta" }
        if let t = Tipos.nombres[ext] { return t }
        return (try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey]))?.localizedTypeDescription ?? "Documento"
    }()

    /// Etiquetas de Finder. Se leen al pedirlas (cada una cuesta una lectura de atributos).
    public lazy var etiquetas: [String] = Etiquetas.leer(url)

    public var ext: String { (nombre as NSString).pathExtension.lowercased() }
    public static func == (a: Elemento, b: Elemento) -> Bool { a.url == b.url }
    public func hash(into h: inout Hasher) { h.combine(url) }
}

public enum Etiquetas {
    public static func leer(_ url: URL) -> [String] {
        (try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
    }
    public static func poner(_ nombres: [String], en url: URL) throws {
        try (url as NSURL).setResourceValue(nombres, forKey: .tagNamesKey)
    }
}

public enum Orden: String, CaseIterable {
    case nombre, modificado, creado, tamano, tipo
    public var titulo: String {
        switch self {
        case .nombre: return "Nombre"
        case .modificado: return "Fecha de modificación"
        case .creado: return "Fecha de creación"
        case .tamano: return "Tamaño"
        case .tipo: return "Tipo"
        }
    }
}

public enum Listado {
    /// Lee una carpeta. Pensado para llamarse fuera del hilo principal.
    public static func leer(_ carpeta: URL, ocultos: Bool) throws -> [Elemento] {
        let urls = try FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: Elemento.claves,
                                                              options: ocultos ? [] : [.skipsHiddenFiles])
        // Al listar /tmp el sistema devuelve rutas de /private/tmp: se mantienen bajo la carpeta pedida, o se perdería la selección.
        let otra = urls.first.map { $0.deletingLastPathComponent().path != carpeta.path } ?? false
        return urls.map { url in autoreleasepool { Elemento(url: otra ? carpeta.hijo(url.lastPathComponent) : url) } }
    }

    public static func ordenar(_ lista: [Elemento], por orden: Orden, ascendente: Bool, carpetasPrimero: Bool) -> [Elemento] {
        func nombre(_ a: Elemento, _ b: Elemento) -> ComparisonResult { a.visible.localizedStandardCompare(b.visible) }
        func comparar(_ a: Elemento, _ b: Elemento) -> ComparisonResult {
            switch orden {
            case .nombre: return nombre(a, b)
            case .modificado: return a.modificado == b.modificado ? .orderedSame : (a.modificado < b.modificado ? .orderedAscending : .orderedDescending)
            case .creado: return a.creado == b.creado ? .orderedSame : (a.creado < b.creado ? .orderedAscending : .orderedDescending)
            case .tamano: return a.tamano == b.tamano ? .orderedSame : (a.tamano < b.tamano ? .orderedAscending : .orderedDescending)
            case .tipo: return a.tipo.localizedStandardCompare(b.tipo)
            }
        }
        return lista.sorted { a, b in
            if carpetasPrimero, a.esCarpeta != b.esCarpeta { return a.esCarpeta }
            let r = comparar(a, b)
            if r == .orderedSame { return orden == .nombre ? a.nombre < b.nombre : nombre(a, b) == .orderedAscending }
            return ascendente ? r == .orderedAscending : r == .orderedDescending
        }
    }

    /// Filtro de la carpeta actual: todas las palabras, sin distinguir mayúsculas ni tildes.
    public static func filtrar(_ lista: [Elemento], _ texto: String) -> [Elemento] {
        let palabras = texto.split(separator: " ").map(String.init)
        guard !palabras.isEmpty else { return lista }
        return lista.filter { e in
            palabras.allSatisfy { e.visible.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    /// Tamaño total sin seguir enlaces. `seguir` permite cancelar.
    public static func tamanoTotal(_ url: URL, seguir: () -> Bool = { true }) -> (bytes: Int64, elementos: Int) {
        var bytes: Int64 = 0, n = 0
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return (0, 0) }
        if st.st_mode & S_IFMT != S_IFDIR { return (Int64(st.st_size), 1) }
        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [], errorHandler: { _, _ in true })
        while let u = e?.nextObject() as? URL {
            if !seguir() { break }
            autoreleasepool {
                let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                if v?.isRegularFile == true { bytes += Int64(v?.fileSize ?? 0) }
                n += 1
            }
        }
        return (bytes, n)
    }
}

/// Nombres en español de los tipos habituales: macOS da muchos en inglés aunque la app esté en español.
enum Tipos {
    static let nombres: [String: String] = {
        var r: [String: String] = [:]
        for (n, e) in [
            ("Texto", "txt text log"), ("Texto Markdown", "md markdown"), ("Texto con formato", "rtf rtfd"), ("Tabla CSV", "csv"), ("Tabla TSV", "tsv"),
            ("Documento PDF", "pdf"), ("Documento de Word", "doc docx"), ("Hoja de Excel", "xls xlsx"), ("Presentación de PowerPoint", "ppt pptx"),
            ("Documento de Pages", "pages"), ("Hoja de Numbers", "numbers"), ("Presentación de Keynote", "key"), ("Libro EPUB", "epub"),
            ("Imagen PNG", "png"), ("Imagen JPEG", "jpg jpeg"), ("Imagen HEIC", "heic heif"), ("Imagen GIF", "gif"), ("Imagen TIFF", "tif tiff"), ("Imagen WebP", "webp"), ("Imagen SVG", "svg"), ("Imagen RAW", "dng cr2 cr3 nef arw raf"), ("Documento de Photoshop", "psd"),
            ("Vídeo QuickTime", "mov"), ("Vídeo MP4", "mp4 m4v"), ("Vídeo", "avi mkv webm"), ("Audio MP3", "mp3"), ("Audio MPEG-4", "m4a aac"), ("Audio WAV", "wav"), ("Audio AIFF", "aif aiff"), ("Audio FLAC", "flac"),
            ("Archivo ZIP", "zip"), ("Archivo comprimido", "tar gz tgz bz2 tbz xz txz 7z rar"), ("Imagen de disco", "dmg iso"), ("Instalador", "pkg mpkg"), ("Aplicación", "app"),
            ("Página web", "html htm"), ("Hoja de estilos CSS", "css"), ("JavaScript", "js mjs"), ("TypeScript", "ts tsx"), ("Datos JSON", "json"), ("Datos XML", "xml"), ("Datos YAML", "yaml yml"), ("Lista de propiedades", "plist"),
            ("Código Swift", "swift"), ("Código Python", "py"), ("Código C", "c h"), ("Guion de Terminal", "sh zsh command"), ("Base de datos", "db sqlite"), ("Tipo de letra", "ttf otf ttc"), ("Calendario", "ics"), ("Contacto", "vcf"), ("Mensaje de correo", "eml"),
        ] { for x in e.split(separator: " ") { r[String(x)] = n } }
        return r
    }()
}
