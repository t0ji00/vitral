import AppKit
import AVFoundation
import AVKit
import Nucleo
import PDFKit
import Quartz
import SwiftUI
import UniformTypeIdentifiers

/// Qué se enseña de un archivo. Se prepara fuera del hilo principal y no deja el archivo abierto, salvo lo que pinta Vista Rápida.
enum Contenido {
    case imagen(NSImage), pdf(PDFDocument, NSImage), texto(String, codigo: Bool), medio(AVURLAsset, audio: Bool), sistema, nada(String?)

    /// Tipos que Vista Rápida podría completar con contenido de internet: se enseña su texto, o solo el icono.
    static let web: Set<String> = ["html", "htm", "xhtml", "xht", "shtml", "webloc", "url", "eml", "emlx"]
    static let webSinTexto: Set<String> = ["webarchive", "mht", "mhtml"]
    static let topeTexto = 120_000
    enum ClaseWeb { case texto, sinTexto, svg }
    /// ¿Vista Rápida pediría algo a internet con este archivo? Mira también a dónde apunta un enlace y el tipo que macOS le da.
    static func claseWeb(_ u: URL) -> ClaseWeb? {
        let r = u.resolvingSymlinksInPath(), ext = [u.pathExtension.lowercased(), r.pathExtension.lowercased()]
        var st = stat()
        guard stat(r.path, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { return nil }
        let t = ((try? r.resourceValues(forKeys: [.contentTypeKey]))?.contentType.map { [$0] } ?? []) + ext.compactMap { UTType(filenameExtension: $0) }
        func es(_ x: UTType) -> Bool { t.contains { $0.conforms(to: x) } }
        if ext.contains(where: webSinTexto.contains) || es(.webArchive) { return .sinTexto }
        if ext.contains(where: ["svg", "svgz"].contains) || es(.svg) { return .svg }
        return ext.contains(where: web.contains) || es(.html) || es(.internetLocation) || es(.emailMessage) ? .texto : nil
    }

    static func preparar(_ e: Elemento) -> (Contenido, [Dato]) {
        var st = stat()
        // Solo archivos normales y con su contenido aquí: abrir una tubería se quedaría esperando y uno de la nube se descargaría.
        guard stat(e.url.path, &st) == 0, st.st_mode & S_IFMT == S_IFREG, !Elemento.sinDatos(st.st_flags), !e.soloNube else { return (.nada(nil), []) }
        guard st.st_size > 0 else { return (.nada("Archivo vacío"), []) }
        let t = UTType(filenameExtension: e.ext) ?? .data
        let web = claseWeb(e.url)
        if web == .sinTexto { return (.nada("Sin vista previa: es una página web guardada."), []) }
        if web == .texto { return (texto(e.url, true) ?? .nada(nil), []) }
        if t.conforms(to: .pdf) { return pdf(e.url, st.st_size) }
        if web == .svg { return (st.st_size < 20_000_000 ? (try? Data(contentsOf: e.url)).flatMap(NSImage.init(data:)).map { .imagen($0) } ?? .nada(nil) : .nada(nil), []) }
        if t.conforms(to: .image) { return imagen(e.url, animada: t.conforms(to: .gif)) }
        if t.conforms(to: .rtf) || t.conforms(to: .rtfd) { return (.sistema, []) }
        let dudoso = ["ts", "mts"].contains(e.ext) || t == .data || t.isDynamic
        if t.conforms(to: .text) || t.conforms(to: .json) || t.conforms(to: .propertyList) || dudoso, let x = texto(e.url, t != .plainText && !["md", "csv", "txt"].contains(e.ext)) { return (x, []) }
        if t.conforms(to: .audiovisualContent) { return medio(e.url, t.conforms(to: .audio)) }
        return (.sistema, [])
    }
    fileprivate static func texto(_ u: URL, _ codigo: Bool) -> Contenido? {
        guard let h = try? FileHandle(forReadingFrom: u), let d = try? h.read(upToCount: topeTexto + 1), !d.isEmpty else { return nil }
        try? h.close()
        let corto = d.prefix(topeTexto), s: String
        if corto.starts(with: [0xFF, 0xFE]) || corto.starts(with: [0xFE, 0xFF]) { s = String(data: corto.prefix(corto.count & ~1), encoding: .utf16) ?? "" }
        else if corto.contains(0) { return nil }
        else {
            // El corte puede caer en mitad de una letra.
            s = (0...3).lazy.compactMap { String(data: corto.dropLast($0), encoding: .utf8) }.first ?? String(data: corto, encoding: .windowsCP1252) ?? String(decoding: corto, as: UTF8.self)
        }
        return .texto(d.count > topeTexto ? s + "\n…" : s, codigo: codigo)
    }
    private static func pdf(_ u: URL, _ n: off_t) -> (Contenido, [Dato]) {
        // Leído en memoria, el archivo no queda abierto y el disco se puede expulsar.
        guard let d = n < 64 << 20 ? (try? Data(contentsOf: u)).flatMap(PDFDocument.init(data:)) : PDFDocument(url: u) else { return (.nada("No se puede leer este PDF."), []) }
        if d.isLocked { return (.nada("PDF protegido con contraseña"), []) }
        guard d.pageCount > 0 else { return (.nada(nil), []) }
        guard let i = pagina(d, 0) else { return (.nada(nil), []) }
        return (.pdf(d, i), [Dato("Páginas", "\(d.pageCount)")])
    }
    /// Una página ya dibujada, con sus anotaciones. Nada del PDF se ejecuta.
    static func pagina(_ d: PDFDocument, _ n: Int) -> NSImage? {
        guard let p = d.page(at: n) else { return nil }
        var t = p.bounds(for: .cropBox).size
        if p.rotation % 180 != 0 { t = NSSize(width: t.height, height: t.width) }
        guard t.width > 0, t.height > 0 else { return nil }
        let k = 1400 / max(t.width, t.height)
        return p.thumbnail(of: NSSize(width: t.width * k, height: t.height * k), for: .cropBox)
    }
    private static func imagen(_ u: URL, animada: Bool) -> (Contenido, [Dato]) {
        guard let f = CGImageSourceCreateWithURL(u as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return (.sistema, []) }
        var datos: [Dato] = []
        if let p = CGImageSourceCopyPropertiesAtIndex(f, 0, nil) as? [CFString: Any], var a = p[kCGImagePropertyPixelWidth] as? Int, var b = p[kCGImagePropertyPixelHeight] as? Int {
            if let o = p[kCGImagePropertyOrientation] as? Int, o > 4 { swap(&a, &b) }
            datos = [Dato("Dimensiones", "\(a) × \(b)")]
        }
        if animada, CGImageSourceGetCount(f) > 1 { return (.sistema, datos) }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1400, kCGImageSourceShouldCacheImmediately: true]
        guard let c = CGImageSourceCreateThumbnailAtIndex(f, 0, o as CFDictionary) else { return (.sistema, datos) }
        return (.imagen(NSImage(cgImage: c, size: NSSize(width: c.width, height: c.height))), datos)
    }
    private static func medio(_ u: URL, _ audio: Bool) -> (Contenido, [Dato]) {
        // Sin permiso para seguir referencias a otros sitios.
        let a = AVURLAsset(url: u, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
        final class Caja: @unchecked Sendable { let c = NSLock(); private var v: [Dato] = [], b = false; var vale: Bool { get { c.withLock { b } } set { c.withLock { b = newValue } } }; var d: [Dato] { get { c.withLock { v } } set { c.withLock { v = newValue } } } }
        let caja = Caja()
        let s = DispatchSemaphore(value: 0)
        Task.detached {
            defer { s.signal() }
            guard (try? await a.load(.isPlayable)) == true else { return }
            caja.vale = true
            guard let t = try? await a.load(.duration), t.isNumeric else { return }
            var x = [Dato("Duración", Formato.duracion(t.seconds))]
            if let v = try? await a.loadTracks(withMediaType: .video).first, let (n, m) = try? await v.load(.naturalSize, .preferredTransform) {
                let r = CGRect(origin: .zero, size: n).applying(m); x.append(Dato("Dimensiones", "\(Int(r.width.rounded())) × \(Int(r.height.rounded()))"))
            }
            caja.d = x
        }
        _ = s.wait(timeout: .now() + 3)
        return (caja.vale ? .medio(a, audio: audio) : .sistema, caja.d)
    }
}

/// Lo que se le da a Vista Rápida. El panel de macOS completa las páginas web y los SVG con contenido de internet, y con eso
/// quien creó el archivo sabría cuándo y desde dónde se abre. Para esos tipos se enseña una copia sin nada remoto: su texto o su dibujo.
final class ParaVer: NSObject, QLPreviewItem {
    let original: URL, previewItemURL: URL!, previewItemTitle: String!
    private init(_ o: URL, _ v: URL) { original = o; previewItemURL = v; previewItemTitle = o.lastPathComponent }
    private static var hechos: [String: ParaVer] = [:]
    private static var carpeta: URL?

    static func de(_ e: Elemento) -> ParaVer {
        guard let c = Contenido.claseWeb(e.url) else { return ParaVer(e.url, e.url) }
        let k = "\(e.url.path)|\(e.modificado.timeIntervalSince1970)|\(e.tamano)"
        if let x = hechos[k] { return x }
        let x = ParaVer(e.url, copia(e, c) ?? URL(fileURLWithPath: "/dev/null"))
        hechos[k] = x
        return x
    }
    private static func copia(_ e: Elemento, _ c: Contenido.ClaseWeb) -> URL? {
        if carpeta == nil {
            let d = FileManager.default.temporaryDirectory.appendingPathComponent("vitral-previa-\(UUID().uuidString)")
            guard mkdir(d.path, 0o700) == 0 else { return nil }
            carpeta = d
        }
        let base = carpeta!.appendingPathComponent(UUID().uuidString)
        var st = stat()
        let aqui = stat(e.url.path, &st) == 0 && !Elemento.sinDatos(st.st_flags) && !e.soloNube
        if aqui, c == .svg, st.st_size < 5_000_000, let i = (try? Data(contentsOf: e.url)).flatMap(NSImage.init(data:)), i.size.width > 0, i.size.height > 0 {
            let k = 1600 / max(i.size.width, i.size.height), w = max(1, Int(i.size.width * k)), h = max(1, Int(i.size.height * k))
            if let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: b)
                i.draw(in: NSRect(x: 0, y: 0, width: w, height: h)); NSGraphicsContext.restoreGraphicsState()
                if let d = b.representation(using: .png, properties: [:]) { return guardar(d, base.appendingPathExtension("png")) }
            }
        }
        var s = aqui ? "Sin vista previa: es una página web guardada." : "Está en la nube. No se descarga hasta que lo pidas."
        if aqui, c != .sinTexto, case .texto(let t, _)? = Contenido.texto(e.url, true) { s = t }
        return guardar(Data(s.utf8), base.appendingPathExtension("txt"))
    }
    private static func guardar(_ d: Data, _ u: URL) -> URL? { FileManager.default.createFile(atPath: u.path, contents: d, attributes: [.posixPermissions: 0o600]) ? u : nil }
    /// Quita las copias. Solo borra la carpeta que creó esta ejecución.
    static func limpiar() {
        hechos = [:]
        if let c = carpeta { try? FileManager.default.removeItem(at: c); carpeta = nil }
    }
}

struct Dato: Hashable { let titulo: String, valor: String; init(_ t: String, _ v: String) { titulo = t; valor = v } }

private final class TextoSinFoco: NSTextView { override var acceptsFirstResponder: Bool { false } }

/// Vista previa y datos de lo seleccionado. La misma vista sirve de panel derecho y de última columna.
final class VistaPrevia: NSView {
    let info = ModeloInfo()
    private(set) var elementos: [Elemento] = []
    private(set) var contenido = Contenido.nada(nil)
    private let marco = NSView(), imagen = NSImageView(), nota = etiqueta("", Tema.redonda(12, .medium), Tema.secundario)
    private let pie = NSStackView(), pagina = etiqueta("", Tema.redonda(11.5, .semibold), Tema.texto)
    private var antes: BotonIcono!, despues: BotonIcono!, bajar: BotonTexto!
    private var hoja = 0, proporcion: CGFloat = 9 / 16
    private var reproductor: AVPlayerView?
    /// El documento se usa solo desde aquí: no admite dos hilos a la vez.
    private static let colaPDF = DispatchQueue(label: "previa.pdf", qos: .userInitiated)
    private var texto: NSScrollView?, sistema: QLPreviewView?
    private let ficha: NSHostingView<VistaInfo>
    private var gen = 0, clave = "", espera: DispatchWorkItem?
    /// Pausa antes de cargar, para no leer cada archivo al pasar por la lista con las flechas.
    static let pausa = 0.15
    private(set) var cargas = 0

    init() {
        ficha = NSHostingView(rootView: VistaInfo(m: info)); ficha.sizingOptions = []
        super.init(frame: .zero)
        marco.wantsLayer = true; marco.layer?.cornerRadius = 10; marco.layer?.cornerCurve = .continuous; marco.layer?.masksToBounds = true
        imagen.imageScaling = .scaleProportionallyUpOrDown
        nota.alignment = .center; nota.maximumNumberOfLines = 3; nota.cell?.usesSingleLineMode = false; nota.lineBreakMode = .byWordWrapping; nota.translatesAutoresizingMaskIntoConstraints = true
        antes = BotonIcono("chevron.left", "Página anterior", tam: 11, self, #selector(paginaAnterior)); despues = BotonIcono("chevron.right", "Página siguiente", tam: 11, self, #selector(paginaSiguiente))
        pagina.alignment = .center
        pie.orientation = .horizontal; pie.spacing = 6; pie.translatesAutoresizingMaskIntoConstraints = true
        [antes, pagina, despues].forEach { pie.addArrangedSubview($0!) }
        bajar = BotonTexto("Descargar para verlo", activo: true) { [weak self] in self?.descargar() }
        bajar.translatesAutoresizingMaskIntoConstraints = true
        [marco, nota, pie, bajar, ficha].forEach { addSubview($0!) }
        marco.addSubview(imagen)
        setAccessibilityLabel("Vista previa")
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(desmontar), name: NSWorkspace.willUnmountNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { sistema?.close(); NSWorkspace.shared.notificationCenter.removeObserver(self) }
    override var isFlipped: Bool { true }

    // MARK: Selección
    func poner(_ e: [Elemento]) {
        elementos = e
        info.poner(e)
        // Si solo cambian las etiquetas, el contenido se queda como está.
        let k = e.map { "\($0.url.path)|\($0.modificado.timeIntervalSince1970)|\($0.tamano)|\($0.soloNube)" }.joined(separator: "\n")
        guard k != clave else { return }
        clave = k
        gen += 1; espera?.cancel()
        // Lo anterior se suelta ya: nadie se queda con el archivo abierto.
        ensenar(.nada(nil))
        guard e.count == 1, let x = e.first, !x.esCarpeta, !x.esPaquete, !x.soloNube else { return }
        let g = gen
        let w = DispatchWorkItem { [weak self] in
            DispatchQueue.global(qos: .userInitiated).async {
                guard self?.gen == g else { return }
                let (c, d) = autoreleasepool { Contenido.preparar(x) }
                DispatchQueue.main.async {
                    guard let self, self.gen == g else { return }
                    self.cargas += 1
                    self.info.detalles = d; self.ensenar(c)
                }
            }
        }
        espera = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pausa, execute: w)
    }
    func vaciar() { if !elementos.isEmpty || !clave.isEmpty { poner([]) } }
    /// Suelta del todo lo que haya en ese disco: el visor del sistema tarda en cerrar el archivo si solo se le quita.
    func soltar(_ disco: URL) {
        guard elementos.contains(where: { $0.url.path.hasPrefix(disco.path + "/") }) || sistema != nil else { return }
        if elementos.contains(where: { $0.url.path.hasPrefix(disco.path + "/") }) { vaciar() }
        if sistema?.previewItem == nil, let v = sistema { v.close(); v.removeFromSuperview(); sistema = nil }
    }
    @objc private func desmontar(_ n: Notification) {
        guard let v = n.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
        soltar(v)
    }

    private func ensenar(_ c: Contenido) {
        contenido = c
        let e = elementos.first
        var icono = false, aviso: String?
        if case .texto(let s, let codigo) = c {
            if texto == nil {
                let t = TextoSinFoco(frame: NSRect(x: 0, y: 0, width: 200, height: 100)); t.isEditable = false; t.isSelectable = false; t.drawsBackground = false; t.textContainerInset = NSSize(width: 6, height: 8)
                t.isVerticallyResizable = true; t.autoresizingMask = .width; t.textContainer?.widthTracksTextView = true
                let d = desplazador(t); marco.addSubview(d); texto = d
            }
            let t = texto!.documentView as! NSTextView
            t.string = s; t.font = codigo ? .monospacedSystemFont(ofSize: 10.5, weight: .regular) : .systemFont(ofSize: 12); t.textColor = Tema.texto
        } else if let t = texto { t.removeFromSuperview(); texto = nil }
        if case .medio(let a, _) = c {
            // El reproductor vive en esta app y suelta el archivo al momento. No empieza solo.
            let v = AVPlayerView(); v.controlsStyle = .inline; v.showsFullScreenToggleButton = false; v.allowsPictureInPicturePlayback = false; v.updatesNowPlayingInfoCenter = false
            v.player = AVPlayer(playerItem: AVPlayerItem(asset: a)); quitarReproductor(); marco.addSubview(v); reproductor = v
            proporcion = info.detalles.first { $0.titulo == "Dimensiones" }.map { let n = $0.valor.split(separator: " ").compactMap { Double($0) }; return n.count == 2 && n[0] > 0 ? n[1] / n[0] : 9 / 16 } ?? 9 / 16
        } else { quitarReproductor() }
        if case .sistema = c, let e {
            if sistema == nil, let v = QLPreviewView(frame: marco.bounds, style: .normal) { v.autostarts = false; v.shouldCloseWithWindow = false; marco.addSubview(v); sistema = v }
            sistema?.isHidden = false; sistema?.previewItem = e.url as NSURL
        } else if let v = sistema, v.previewItem != nil { v.previewItem = nil; v.isHidden = true }
        switch c {
        case .imagen(let i), .pdf(_, let i): imagen.image = i
        case .nada(let m):
            icono = true; aviso = m
            imagen.image = elementos.count > 1 ? NSImage(named: NSImage.multipleDocumentsName) : e.map(Iconos.yo.icono)
            if e?.soloNube == true, elementos.count == 1 { aviso = "Está en la nube. No se descarga hasta que lo pidas." }
        default: imagen.image = nil
        }
        imagen.isHidden = imagen.image == nil
        marco.layer?.backgroundColor = icono ? nil : NSColor.gray.withAlphaComponent(0.12).cgColor
        nota.stringValue = aviso ?? ""; nota.isHidden = aviso == nil
        bajar.isHidden = !(elementos.count == 1 && e?.soloNube == true); bajar.isEnabled = true
        hoja = 0
        if case .pdf(let d, _) = c { pie.isHidden = d.pageCount < 2; rotularPagina() } else { pie.isHidden = true }
        needsLayout = true; layoutSubtreeIfNeeded()
    }

    private func quitarReproductor() {
        guard let r = reproductor else { return }
        r.player?.pause(); r.player?.replaceCurrentItem(with: nil); r.player = nil; r.removeFromSuperview(); reproductor = nil
    }

    override func layout() {
        super.layout()
        let m: CGFloat = 14, w = max(0, bounds.width - m * 2), tope = bounds.height * 0.62
        var h: CGFloat
        switch contenido {
        case .imagen(let i), .pdf(_, let i): h = min(tope, w * i.size.height / max(1, i.size.width))
        case .nada: h = elementos.isEmpty ? 0 : min(120, tope)
        case .medio(_, let audio): h = audio ? min(110, tope) : min(tope, (w * proporcion).rounded())
        default: h = tope
        }
        h = h.rounded()
        marco.frame = NSRect(x: m, y: m, width: w, height: h)
        for v in [imagen, texto, reproductor, sistema] as [NSView?] { v?.frame = marco.bounds }
        var y = m + h + 8
        if !nota.isHidden { let a = nota.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: w, height: 60)).height; nota.frame = NSRect(x: m, y: y, width: w, height: a); y += a + 8 }
        if !bajar.isHidden { let s = bajar.intrinsicContentSize; bajar.frame = NSRect(x: (bounds.width - s.width) / 2, y: y, width: s.width, height: s.height); y += s.height + 8 }
        if !pie.isHidden { let s = pie.fittingSize; pie.frame = NSRect(x: (bounds.width - max(s.width, 150)) / 2, y: y, width: max(s.width, 150), height: 26); y += 30 }
        ficha.frame = NSRect(x: 0, y: y, width: bounds.width, height: max(0, bounds.height - y))
    }

    // MARK: PDF y nube
    var paginaActual: Int { if case .pdf = contenido { return hoja + 1 }; return 0 }
    @objc func paginaAnterior(_ s: Any?) { pasar(-1) }
    @objc func paginaSiguiente(_ s: Any?) { pasar(1) }
    private func pasar(_ n: Int) {
        guard case .pdf(let d, _) = contenido, (0..<d.pageCount).contains(hoja + n) else { return }
        hoja += n; rotularPagina()
        let g = gen, h = hoja
        Self.colaPDF.async { [weak self] in
            guard let self, self.gen == g, self.hoja == h else { return }
            let i = autoreleasepool { Contenido.pagina(d, h) }
            DispatchQueue.main.async { if self.gen == g, self.hoja == h, let i { self.contenido = .pdf(d, i); self.imagen.image = i; self.needsLayout = true } }
        }
    }
    private func rotularPagina() {
        guard case .pdf(let d, _) = contenido else { return }
        pagina.stringValue = "\(hoja + 1) de \(d.pageCount)"
        antes.isEnabled = hoja > 0; despues.isEnabled = hoja + 1 < d.pageCount
    }
    private func descargar() {
        guard let u = elementos.first?.url else { return }
        // Al llegar el contenido, la carpeta avisa del cambio y la vista previa se carga sola.
        do { try FileManager.default.startDownloadingUbiquitousItem(at: u); nota.stringValue = "Descargando…"; bajar.isEnabled = false } catch { nota.stringValue = "No se pudo descargar. Ábrelo para traerlo." }
        needsLayout = true
    }
    /// Para las pruebas: lo que se ve ahora.
    var descripcion: String {
        switch contenido {
        case .imagen: return "imagen"
        case .pdf: return "pdf"
        case .texto(let s, _): return "texto:" + s.prefix(40)
        case .medio(let a, _): return "medio:" + a.url.lastPathComponent + (reproductor?.player?.rate == 0 ? "" : " sonando")
        case .sistema: return "sistema:" + (sistema?.previewItem?.previewItemURL?.lastPathComponent ?? "nada")
        case .nada(let m): return "nada" + (m.map { ":" + $0 } ?? "")
        }
    }
    var enNube: Bool { !bajar.isHidden }
    var sueltaTodo: Bool { if case .pdf = contenido { return false }; return texto == nil && reproductor == nil && sistema?.previewItem == nil }
}

/// Borde izquierdo del panel: se arrastra para cambiar el ancho.
final class AsaAncho: NSView {
    var alMover: ((CGFloat) -> Void)?, alSoltar: (() -> Void)?
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func mouseDown(with e: NSEvent) {
        var x = e.locationInWindow.x
        while let n = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            alMover?(x - n.locationInWindow.x); x = n.locationInWindow.x
            if n.type == .leftMouseUp { break }
        }
        alSoltar?()
    }
}
