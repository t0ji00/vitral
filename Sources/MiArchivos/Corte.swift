import AppKit
import Nucleo

/// Lo cortado con ⌘X, común a todas las ventanas. Cortar no toca ningún archivo: solo recuerda qué mover al pegar.
/// En el portapapeles va una copia normal, así que otra app nunca mueve ni borra el original.
final class Corte {
    static let yo = Corte()
    static let cambio = Notification.Name("es.miarchivos.corte")
    /// En las pruebas, uno propio: el portapapeles de la persona no se toca.
    static let tablon: NSPasteboard = Entorno.pruebas ? .withUniqueName() : .general

    private(set) var urls: [URL] = []
    private var rutas: Set<String> = [], version = -1
    private var reloj: Timer?

    /// Lo cortado, si nadie ha cambiado el portapapeles desde entonces.
    var vigente: [URL] { revisar(); return urls }
    func contiene(_ u: URL) -> Bool { !rutas.isEmpty && rutas.contains(u.path) }

    func cortar(_ u: [URL]) {
        guard !u.isEmpty else { return }
        Self.tablon.clearContents(); Self.tablon.writeObjects(u as [NSURL])
        poner(u)
    }
    /// `vaciar` quita también la copia del portapapeles, si sigue siendo la nuestra.
    func anular(vaciar: Bool = false) {
        guard !urls.isEmpty else { return }
        if vaciar, Self.tablon.changeCount == version { Self.tablon.clearContents() }
        poner([])
    }
    @objc private func revisar() { if !urls.isEmpty, Self.tablon.changeCount != version { anular() } }

    private func poner(_ u: [URL]) {
        urls = u; rutas = Set(u.map(\.path)); version = Self.tablon.changeCount
        reloj?.invalidate(); reloj = nil
        // macOS no avisa de que otra app ha cambiado el portapapeles. Solo se mira mientras hay algo cortado.
        if !u.isEmpty { let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.revisar() }; t.tolerance = 0.5; RunLoop.main.add(t, forMode: .common); reloj = t }
        NotificationCenter.default.post(name: Self.cambio, object: nil)
    }

    /// Discos, carpetas de la persona que macOS no deja mover, lo protegido y lo que está en un sitio sin permiso de escritura.
    static func sePuede(_ u: URL) -> Bool {
        let madre = u.deletingLastPathComponent()
        guard u.path != "/", !Entorno.enPapelera(u), !fijas.contains(u.path), access(madre.path, W_OK) == 0, let s = Disco.info(u) else { return false }
        if s.st_flags & UInt32(SF_RESTRICTED | SF_IMMUTABLE | SF_NOUNLINK | UF_IMMUTABLE | UF_APPEND) != 0 { return false }
        if let m = Disco.info(madre), m.st_dev != s.st_dev { return false }
        return true
    }
    private static let fijas: Set<String> = {
        let f = FileManager.default, d: [FileManager.SearchPathDirectory] = [.desktopDirectory, .documentDirectory, .downloadsDirectory, .libraryDirectory, .moviesDirectory, .musicDirectory, .picturesDirectory, .sharedPublicDirectory, .applicationDirectory]
        return Set(d.flatMap { f.urls(for: $0, in: [.userDomainMask, .localDomainMask]) }.map(\.path) + [f.homeDirectoryForCurrentUser.path, "/Users", "/Users/Shared"])
    }()
}
