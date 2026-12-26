import AppKit
import UniformTypeIdentifiers

/// Vitral como app con la que las demás abren carpetas. Dos ajustes de macOS, ambos del usuario y sin permisos especiales:
///  - Launch Services: qué app abre los discos (`public.volume`). Para las carpetas (`public.folder`) macOS 27.2.1 rechaza cualquier cambio
///    (-50, incluso para volver a poner Finder); se intenta por si otra versión lo admite y, si no, las sigue abriendo Finder.
///  - `NSFileViewer` global: a quién le pide AppKit «Mostrar en Finder». Cada app lo lee al arrancar.
/// Si se borra Vitral, macOS vuelve solo a Finder en ambos casos.
final class Predeterminada: ObservableObject {
    static let yo = Predeterminada()
    static let finder = "com.apple.finder"
    static var urlFinder: URL { NSWorkspace.shared.urlForApplication(withBundleIdentifier: finder) ?? URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app") }
    private static let tipos: [(String, UTType)] = [("carpeta", .folder), ("disco", .volume)]
    private static let clave = "predeterminadaAntes"
    private static let propia = Bundle.main.bundleIdentifier ?? "es.miarchivos.app"

    /// Lo que hay ahora de verdad en macOS, no lo último que se eligió.
    @Published private(set) var activa = false
    /// Si también las carpetas que otras apps abren directamente llegan aquí.
    @Published private(set) var carpetas = false
    @Published private(set) var ocupada = false
    @Published private(set) var problema = ""

    private static func app(_ t: UTType) -> String { NSWorkspace.shared.urlForApplication(toOpen: t).flatMap { Bundle(url: $0)?.bundleIdentifier } ?? finder }
    private static var visor: String? {
        get { CFPreferencesCopyValue("NSFileViewer" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String }
        set {
            CFPreferencesSetValue("NSFileViewer" as CFString, newValue as CFString?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
    }
    static var estado: String { tipos.map { "\($0.0)=\(app($0.1))" }.joined(separator: " ") + " mostrar=\(visor ?? "sin definir")" }

    func mirar() {
        guard !Entorno.pruebas, !ocupada else { return }
        activa = Self.app(.volume) == Self.propia && Self.visor == Self.propia
        carpetas = Self.app(.folder) == Self.propia
    }

    func cambiar(_ si: Bool, _ fin: (() -> Void)? = nil) {
        guard !Entorno.pruebas, !ocupada else { fin?(); return }
        ocupada = true; problema = ""; activa = si
        var destino: [URL]
        if si {
            // Se anota lo que había una sola vez y sin contar lo que ya fuera de Vitral.
            var antes = Ajustes.almacen.dictionary(forKey: Self.clave) as? [String: String] ?? [:]
            for (n, t) in Self.tipos where Self.app(t) != Self.propia { antes[n] = Self.app(t) }
            if Self.visor != Self.propia { antes["mostrar"] = Self.visor }
            Ajustes.almacen.set(antes, forKey: Self.clave)
            destino = Self.tipos.map { _ in Bundle.main.bundleURL }
            Self.visor = Self.propia
        } else {
            let antes = Ajustes.almacen.dictionary(forKey: Self.clave) as? [String: String] ?? [:]
            destino = Self.tipos.map { antes[$0.0].flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } ?? Self.urlFinder }
            Self.visor = antes["mostrar"]
        }
        Task { @MainActor in
            for (i, t) in Self.tipos.enumerated() where Self.app(t.1) != Bundle(url: destino[i])?.bundleIdentifier {
                // macOS puede preguntar en pantalla antes de cambiarlo; lo contesta la persona.
                do { try await NSWorkspace.shared.setDefaultApplication(at: destino[i], toOpen: t.1) } catch {
                    let causa = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
                    if t.1 == .folder { continue }
                    problema = causa?.code == -128 ? (si ? "Los discos siguen abriéndose en Finder: en la pregunta de macOS se eligió no cambiar." : "Los discos siguen abriéndose aquí: en la pregunta de macOS se eligió no cambiar.") : "macOS no aceptó el cambio de los discos: \(error.localizedDescription)"
                }
            }
            ocupada = false
            mirar()
            if activa != si, problema.isEmpty { problema = "macOS no aceptó el cambio." }
            fin?()
        }
    }

    /// `--predeterminada estado|si|no`: lo mismo que el interruptor, sin abrir la ventana.
    static func orden(_ o: String) -> Never {
        print("antes:", estado)
        guard o == "si" || o == "no" else { exit(0) }
        yo.cambiar(o == "si") { print("ahora:", estado, yo.problema); exit(yo.problema.isEmpty ? 0 : 1) }
        RunLoop.main.run(until: Date() + 90)
        print("macOS no respondió: puede haber una pregunta en pantalla."); exit(2)
    }
}
