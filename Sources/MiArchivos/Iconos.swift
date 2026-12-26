import AppKit
import Nucleo
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Iconos por tipo y miniaturas bajo demanda, con memoria limitada.
final class Iconos {
    static let yo = Iconos()
    private let minis = NSCache<NSString, NSImage>()
    private var porTipo: [String: NSImage] = [:]
    private let propios = NSCache<NSString, NSImage>()

    init() {
        minis.countLimit = 400
        minis.totalCostLimit = 64 << 20
        propios.countLimit = 200
        listos.totalCostLimit = 24 << 20
    }

    private var tintada: (UInt32, NSImage)?
    /// La carpeta estándar teñida con el acento: se conserva su luz y se cambian tono y saturación.
    private func carpetaDeAcento() -> NSImage {
        let a = Ajustes.yo.acento
        if let t = tintada, t.0 == a { return t.1 }
        let base = NSWorkspace.shared.icon(for: .folder), l = 288
        guard let g = CGContext(data: nil, width: l, height: l, bitsPerComponent: 8, bytesPerRow: l * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let datos = g.data else { return base }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: false)
        base.draw(in: NSRect(x: 0, y: 0, width: l, height: l))
        NSGraphicsContext.restoreGraphicsState()
        // La luz media de la carpeta pasa a ser la del acento; lo más claro o más oscuro lo sigue siendo.
        let px = datos.bindMemory(to: UInt8.self, capacity: l * l * 4), c = Tema.acento.usingColorSpace(.sRGB)!
        func luz(_ i: Int) -> Double { 0.3 * Double(px[i]) + 0.59 * Double(px[i + 1]) + 0.11 * Double(px[i + 2]) }
        var suma = 0.0, alfa = 0.0
        for i in stride(from: 0, to: l * l * 4, by: 4) { suma += luz(i); alfa += Double(px[i + 3]) }
        guard suma > 0 else { return base }
        let k = alfa / suma
        for i in stride(from: 0, to: l * l * 4, by: 4) where px[i + 3] > 0 {
            let v = luz(i) * k, tope = Double(px[i + 3])
            px[i] = UInt8(min(tope, v * c.redComponent)); px[i + 1] = UInt8(min(tope, v * c.greenComponent)); px[i + 2] = UInt8(min(tope, v * c.blueComponent))
        }
        guard let cg = g.makeImage() else { return base }
        let i = NSImage(cgImage: cg, size: NSSize(width: 144, height: 144))
        tintada = (a, i)
        return i
    }

    func icono(_ e: Elemento) -> NSImage {
        if e.esCarpeta, Ajustes.yo.carpetasAcento { return carpetaDeAcento() }
        if e.esCarpeta || e.esPaquete || e.esEnlace {
            let k = "\(e.url.path)|\(e.modificado.timeIntervalSince1970)" as NSString
            if let i = propios.object(forKey: k) { return i }
            let i = NSWorkspace.shared.icon(forFile: e.url.path)
            propios.setObject(i, forKey: k)
            return i
        }
        if let i = porTipo[e.ext] { return i }
        let i = NSWorkspace.shared.icon(for: UTType(filenameExtension: e.ext) ?? .data)
        porTipo[e.ext] = i
        return i
    }

    private let listos = NSCache<NSString, NSImage>()
    /// El icono ya dibujado al tamaño justo: pintarlo es copiar píxeles, en vez de recomponerlo en cada celda.
    func iconoListo(_ e: Elemento, _ lado: CGFloat, escala: CGFloat) -> NSImage {
        let propio = e.esCarpeta || e.esPaquete || e.esEnlace, tinte = e.esCarpeta && Ajustes.yo.carpetasAcento
        let k = "\(tinte ? "acento\(Ajustes.yo.acento)" : propio ? "\(e.url.path)|\(e.modificado.timeIntervalSince1970)" : "." + e.ext)|\(Int(lado))|\(escala)" as NSString
        if let i = listos.object(forKey: k) { return i }
        let px = Int(lado * escala)
        guard let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return icono(e) }
        r.size = NSSize(width: lado, height: lado)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        icono(e).draw(in: NSRect(x: 0, y: 0, width: lado, height: lado))
        NSGraphicsContext.restoreGraphicsState()
        let i = NSImage(size: r.size); i.addRepresentation(r)
        listos.setObject(i, forKey: k, cost: px * px * 4)
        return i
    }

    private func clave(_ e: Elemento, _ lado: CGFloat) -> NSString { "\(e.url.path)|\(e.modificado.timeIntervalSince1970)|\(e.tamano)|\(Int(lado))" as NSString }

    func guardada(_ e: Elemento, _ lado: CGFloat) -> NSImage? { minis.object(forKey: clave(e, lado)) }

    /// Pide la miniatura. Devuelve la petición para poder anularla al reciclar la celda.
    func pedir(_ e: Elemento, _ lado: CGFloat, escala: CGFloat, _ listo: @escaping (NSImage) -> Void) -> QLThumbnailGenerator.Request? {
        guard !e.esCarpeta, !e.esPaquete, !e.esEnlace, !e.soloNube, e.tamano > 0 else { return nil }
        let k = clave(e, lado)
        let p = QLThumbnailGenerator.Request(fileAt: e.url, size: CGSize(width: lado, height: lado), scale: escala, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: p) { [weak self] r, _ in
            guard let r else { return }
            let i = r.nsImage, c = r.cgImage
            DispatchQueue.main.async {
                self?.minis.setObject(i, forKey: k, cost: c.bytesPerRow * c.height)
                listo(i)
            }
        }
        return p
    }
    func anular(_ p: QLThumbnailGenerator.Request) { QLThumbnailGenerator.shared.cancel(p) }
}

/// Imagen de un elemento: icono al instante y miniatura cuando llega.
final class VistaIcono: NSView {
    private var imagen: NSImage?
    private var esMini = false
    private var peticion: QLThumbnailGenerator.Request?
    private(set) var elemento: Elemento?
    var atenuada = false { didSet { alphaValue = atenuada ? 0.5 : 1 } }

    func poner(_ e: Elemento?, lado: CGFloat) {
        if let p = peticion { Iconos.yo.anular(p); peticion = nil }
        elemento = e
        guard let e else { imagen = nil; needsDisplay = true; return }
        atenuada = e.oculto
        if let m = Iconos.yo.guardada(e, lado) { imagen = m; esMini = true } else {
            imagen = Iconos.yo.iconoListo(e, lado, escala: window?.backingScaleFactor ?? 2); esMini = false
            peticion = Iconos.yo.pedir(e, lado, escala: window?.backingScaleFactor ?? 2) { [weak self] i in
                guard let self, self.elemento === e else { return }
                self.imagen = i; self.esMini = true; self.peticion = nil; self.needsDisplay = true
            }
        }
        needsDisplay = true
    }
    /// Zona que ocupa de verdad la imagen, para la animación de Vista Rápida.
    var marco: NSRect {
        guard let s = imagen?.size, s.width > 0, s.height > 0 else { return bounds }
        let k = min(bounds.width / s.width, bounds.height / s.height)
        return NSRect(x: bounds.midX - s.width * k / 2, y: bounds.midY - s.height * k / 2, width: s.width * k, height: s.height * k)
    }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func draw(_ r: NSRect) {
        guard let imagen else { return }
        let m = marco
        guard esMini else { imagen.draw(in: m); return }
        let rad = min(8, m.width * 0.08)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: m, xRadius: rad, yRadius: rad).addClip()
        imagen.draw(in: m)
        NSGraphicsContext.restoreGraphicsState()
        Tema.linea.setStroke()
        NSBezierPath(roundedRect: m.insetBy(dx: 0.5, dy: 0.5), xRadius: rad, yRadius: rad).stroke()
    }
}
