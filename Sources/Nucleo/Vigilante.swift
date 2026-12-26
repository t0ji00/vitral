import CoreServices
import Foundation

/// Avisa cuando cambia el contenido directo de alguna de las carpetas vigiladas. Usa FSEvents: sin sondeo.
public final class Vigilante {
    private var flujo: FSEventStreamRef?
    private var reales: [String: URL] = [:]
    private let cola = DispatchQueue(label: "vigilante", qos: .utility)
    /// Se llama en el hilo principal con las carpetas que cambiaron.
    public var alCambiar: (([URL]) -> Void)?

    public init() {}

    public func vigilar(_ carpetas: [URL]) {
        var nuevas: [String: URL] = [:]
        for c in carpetas { nuevas[Self.real(c.path)] = c }
        if Set(nuevas.keys) == Set(reales.keys), flujo != nil { return }
        parar()
        reales = nuevas
        guard !nuevas.isEmpty else { return }
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let cb: FSEventStreamCallback = { _, info, n, paths, flags, _ in
            guard let info, let lista = unsafeBitCast(paths, to: NSArray.self) as? [String] else { return }
            let yo = Unmanaged<Vigilante>.fromOpaque(info).takeUnretainedValue()
            var tocadas = Set<String>()
            var todo = false
            for i in 0..<n {
                if flags[i] & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 { todo = true }
                var p = lista[i]
                if p.count > 1, p.hasSuffix("/") { p.removeLast() }
                tocadas.insert(p)
            }
            DispatchQueue.main.async {
                let urls = yo.reales.filter { todo || tocadas.contains($0.key) }.map(\.value)
                if !urls.isEmpty { yo.alCambiar?(urls) }
            }
        }
        flujo = FSEventStreamCreate(nil, cb, &ctx, Array(nuevas.keys) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.25,
                                    UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer))
        if let flujo {
            FSEventStreamSetDispatchQueue(flujo, cola)
            FSEventStreamStart(flujo)
        }
    }

    public func parar() {
        guard let f = flujo else { return }
        FSEventStreamStop(f); FSEventStreamInvalidate(f); FSEventStreamRelease(f)
        flujo = nil
        cola.sync {}
    }

    deinit { parar() }

    public static func real(_ p: String) -> String {
        guard let r = realpath(p, nil) else { return p }
        defer { free(r) }
        return String(cString: r)
    }
}
