import Darwin
import Foundation
import Nucleo

private func si(_ c: Bool, _ q: @autoclosure () -> String = "", linea: Int = #line) { Banco.si(c, q(), linea: linea) }

private extension Caja {
    var zona: URL { u(".papelera") }
    /// Motor con Papelera anotada y permiso para borrar solo dentro de ella.
    func conRegistro() -> (Motor, RegistroPapelera, FuenteDirecta) {
        let r = RegistroPapelera(archivo: u("registro.json")), m = Motor(papelera: PapeleraAnotada(papelera, r), raizPermitida: Banco.raiz)
        m.zonasBorrado = { [zona] in [zona] }
        return (m, r, FuenteDirecta(zonas: { [zona] in [zona] }, registro: r, cajas: true))
    }
    @discardableResult func app(_ n: String, _ id: String?, en d: String = "Aplicaciones", extra: [String: Any] = [:]) -> URL {
        let a = d + "/" + n + ".app"
        archivo(a + "/Contents/MacOS/" + n, "binario")
        var p: [String: Any] = ["CFBundleName": n, "CFBundleShortVersionString": "1.2"]; p["CFBundleIdentifier"] = id
        try! PropertyListSerialization.data(fromPropertyList: p.merging(extra) { $1 }, format: .xml, options: 0).write(to: u(a + "/Contents/Info.plist"))
        return u(a)
    }
    func desinstalador(grupos: [String: [String]] = [:]) -> Desinstalador {
        carpeta("Aplicaciones"); carpeta("Biblioteca")
        var l = Desinstalador.Lugares(apps: [u("Aplicaciones")], biblioteca: u("Biblioteca"), bibliotecaMac: u("BibliotecaMac"), casks: [u("Caskroom")], idPropio: "es.miarchivos.app", urlPropia: nil)
        l.firma = { (grupos[$0.deletingPathExtension().lastPathComponent] ?? [], "EQUIPO1234") }
        return Desinstalador(l)
    }
}

func pruebasPapelera() {
    print("Papelera")
    Banco.prueba("lista con su origen y restaura en su sitio; ⌘Z lo devuelve") { c in
        let (m, r, f) = c.conRegistro()
        let a = c.archivo("docs/ñandú.txt", "uno"); c.archivo("docs/carpeta/x.txt")
        _ = m.enviarAPapelera([a, c.u("docs/carpeta")])
        let l = try f.listar().sorted { $0.nombre < $1.nombre }
        si(l.map(\.nombre) == ["carpeta", "ñandú.txt"], "\(l.map(\.nombre))"); si(l.allSatisfy { $0.origen?.deletingLastPathComponent().path == c.u("docs").path }); si(l[0].esCarpeta && l[0].tamano == nil && l[1].tamano == 3)
        si(RegistroPapelera(archivo: c.u("registro.json")).origen(l[1].url)?.path == a.path, "se recuerda al reabrir"); si((Disco.info(c.u("registro.json"))!.st_mode & 0o777) == 0o600)
        let x = m.restaurar(l[1].url, id: l[1].id, a: l[1].origen!, resolver: c.nunca)
        si(x.fallos.isEmpty && c.lee("docs/ñandú.txt") == "uno"); si(r.presentes().count == 1, "olvida lo que ya no está")
        let v = m.deshacer(x.pasos); si(v.fallos.isEmpty && !c.hay("docs/ñandú.txt")); si(try f.listar().contains { $0.nombre == "ñandú.txt" && $0.origen?.path == a.path })
    }
    Banco.prueba("restaurar con el sitio ocupado: pregunta siempre y no pisa") { c in
        let (m, _, f) = c.conRegistro(), a = c.archivo("d/a.txt", "viejo")
        func enviado() throws -> EnPapelera { _ = m.enviarAPapelera([a]); c.archivo("d/a.txt", "nuevo"); return try f.listar().first { (try? String(contentsOf: $0.url, encoding: .utf8)) == "viejo" }! }
        var e = try enviado()
        var x = m.restaurar(e.url, a: a, resolver: c.responde(.cancelar)); si(x.cancelado && c.lee("d/a.txt") == "nuevo" && Disco.existe(e.url)); si(c.preguntas == 1)
        x = m.restaurar(e.url, a: a, resolver: c.responde(.omitir)); si(x.omitidos == 1 && Disco.existe(e.url))
        x = m.restaurar(e.url, a: a, resolver: c.responde(.conservarAmbos)); si(c.lee("d/a 2.txt") == "viejo" && c.lee("d/a.txt") == "nuevo")
        unlink(c.u("d/a 2.txt").path); c.archivo("d/a.txt", "viejo"); e = try enviado()
        x = m.restaurar(e.url, a: a, resolver: c.responde(.reemplazar)); si(c.lee("d/a.txt") == "viejo"); si(try f.listar().contains { (try? String(contentsOf: $0.url, encoding: .utf8)) == "nuevo" }, "lo reemplazado va a la Papelera")
        _ = m.deshacer(x.pasos); si(c.lee("d/a.txt") == "nuevo", "⌘Z")
    }
    Banco.prueba("si la carpeta de origen ya no existe, avisa y no crea nada") { c in
        let (m, _, f) = c.conRegistro(), a = c.archivo("ida/a.txt")
        _ = m.enviarAPapelera([a]); rmdir(c.u("ida").path)
        let e = try f.listar()[0], x = m.restaurar(e.url, id: e.id, a: e.origen!, resolver: c.nunca)
        si(x.fallos.first?.error.codigo == ENOENT && Disco.existe(e.url) && !c.hay("ida"))
        si(m.restaurar(e.url, id: (e.id ?? 0) + 1, a: c.u("a.txt"), resolver: c.nunca).fallos.count == 1 && Disco.existe(e.url), "si cambió, no se toca")
    }
    Banco.prueba("el origen no se atribuye a otro archivo que ocupe el mismo nombre") { c in
        let r = RegistroPapelera(archivo: nil), t = c.archivo("p/a.txt"); r.anotar(original: c.u("casa/a.txt"), enPapelera: t)
        si(r.origen(t) != nil); rename(t.path, c.u("p/otro").path); c.archivo("p/a.txt", "distinto"); si(r.origen(t) == nil && r.presentes().isEmpty)
    }
    Banco.prueba("eliminar para siempre: solo dentro de la Papelera, sin seguir enlaces") { c in
        let (m, _, f) = c.conRegistro()
        c.archivo("fuera/importante.txt", "no tocar"); c.archivo("d/con enlaces/dentro/x.txt")
        symlink(c.u("fuera").path, c.u("d/con enlaces/dir").path); symlink(c.u("fuera/importante.txt").path, c.u("d/con enlaces/arch").path); symlink("..", c.u("d/con enlaces/arriba").path)
        symlink(c.u("fuera").path, c.u("d/enlace").path); c.archivo("d/se queda.txt")
        let antes = c.huella(c.u("fuera"))
        _ = m.enviarAPapelera([c.u("d/con enlaces"), c.u("d/enlace"), c.u("d/se queda.txt")])
        let l = try f.listar(), borrar = l.filter { $0.nombre != "se queda.txt" }
        let x = m.eliminarDefinitivamente(borrar.map { ($0.url, $0.id) })
        si(x.fallos.isEmpty && x.finales.count == 2 && x.pasos.isEmpty, "\(x.fallos)"); si(try f.listar().map(\.nombre) == ["se queda.txt"]); si(c.huella(c.u("fuera")) == antes, "lo de fuera, intacto")
        // Rutas tramposas.
        symlink(c.u("fuera").path, c.zona.appendingPathComponent("puerta").path)
        for (n, u) in [("fuera", c.u("fuera/importante.txt")), ("a través de un enlace", c.zona.appendingPathComponent("puerta/importante.txt")), ("la propia Papelera", c.zona), ("con ..", URL(string: c.zona.absoluteString + "/../fuera/importante.txt")!), ("vecina", c.archivo(".papelera2/a.txt"))] {
            let y = m.eliminarDefinitivamente([(u, nil)]); si(y.fallos.count == 1 && y.finales.isEmpty, n)
        }
        si(c.huella(c.u("fuera")) == antes && Disco.existe(c.zona) && c.hay(".papelera2/a.txt"))
        si(c.motor.eliminarDefinitivamente([(try f.listar().first { $0.nombre == "se queda.txt" }!.url, nil)]).fallos.count == 1, "un motor sin zonas no borra nada")
    }
    Banco.prueba("eliminar: bloqueados aparte, permisos raros, cambios y cancelar") { c in
        let (m, _, f) = c.conRegistro()
        c.archivo("d/caja/bloqueado.txt"); c.archivo("d/caja/normal.txt"); c.archivo("d/cerrada/x.txt"); c.archivo("d/z.txt")
        chflags(c.u("d/caja/bloqueado.txt").path, UInt32(UF_IMMUTABLE))
        _ = m.enviarAPapelera([c.u("d/caja"), c.u("d/cerrada"), c.u("d/z.txt")])
        func e(_ n: String) throws -> EnPapelera { try f.listar().first { $0.nombre == n }! }
        chmod(try e("cerrada").url.path, 0o000)   // ya dentro: una carpeta así no se deja mover
        let k = try e("caja"), h = c.huella(k.url)
        let x = m.eliminarDefinitivamente([(k.url, k.id)]); si(x.fallos.first?.error.codigo == Motor.codigoBloqueado && c.huella(k.url) == h, "ni siquiera lo de alrededor")
        si(m.eliminarDefinitivamente([(k.url, k.id)], bloqueados: true).fallos.isEmpty && !Disco.existe(k.url))
        si(m.eliminarDefinitivamente([(try e("cerrada").url, nil)]).fallos.isEmpty)
        let z = try e("z.txt"); si(m.eliminarDefinitivamente([(z.url, (z.id ?? 0) + 1)]).fallos.count == 1 && Disco.existe(z.url), "si cambió, no se borra")
        let t = Trabajo(); t.cancelar(); si(m.eliminarDefinitivamente([(z.url, z.id)], trabajo: t).cancelado && Disco.existe(z.url))
    }
    Banco.prueba("lo que cuenta Finder se entiende, y lo raro se descarta") { c in
        let s = #"[{"u":"file:///U/x/.Trash/A%20%C3%B1.txt","n":"A ñ.txt","s":12,"d":1700000000.5,"c":"documentFile"},{"u":"file:///U/x/.Trash/Carpeta/","n":"Carpeta","s":null,"d":0,"c":"folder"},{"u":"http://x/y","n":"y","s":1,"d":0,"c":"?"}]"#
        let l = try FuenteFinder.interpretar(s) { _ in nil }
        si(l.map(\.nombre) == ["A ñ.txt", "Carpeta"] && l[0].tamano == 12 && l[1].tamano == nil && l[1].esCarpeta && l[1].url.path == "/U/x/.Trash/Carpeta" && !l[1].url.absoluteString.hasSuffix("/"), "\(l)")
        si((try? FuenteFinder.interpretar("no") { _ in nil }) == nil)
        for g in [FuenteFinder.guionListar, FuenteFinder.guionTraer] { let (k, o) = Banco.orden("/usr/bin/osacompile", ["-l", "JavaScript", "-e", g, "-o", c.u("g\(g.count).scpt").path]); si(k == 0, o) }
    }
}

func pruebasDesinstalar() {
    print("Desinstalar apps")
    func pon(_ c: Caja, _ l: [String]) { for x in l { if x.hasSuffix("/") { c.carpeta("Biblioteca/" + x) } else { c.archivo("Biblioteca/" + x) } } }
    Banco.prueba("identificadores parecidos: solo marca lo exacto") { c in
        let foto = c.app("Foto", "com.acme.foto"); c.app("Foto Pro", "com.acme.foto.pro"); c.app("Fotón", "com.acme.foton")
        pon(c, ["Application Support/com.acme.foto/datos.db", "Application Support/com.acme.foto.pro/datos.db", "Application Support/com.acme.foton/x", "Application Support/Foto/x", "Application Support/Acme/x", "Application Support/Otra/x",
                "Caches/com.acme.foto/c", "Caches/com.acme.foto.ayuda/c", "Caches/com.acme.foto.pro.extra/c", "Preferences/com.acme.foto.plist", "Preferences/com.acme.foto.pro.plist", "Preferences/COM.acme.Foto2.plist",
                "Preferences/ByHost/com.acme.foto.0A1B2C3D-0000-1111-2222-333344445555.plist", "Containers/com.acme.foto/Data/x", "Logs/Foto/l", "Logs/com.acme.foto/l", "Saved Application State/com.acme.foto.savedState/w", "LaunchAgents/com.acme.foto.plist"])
        let d = c.desinstalador(), t = d.instaladas(), a = t.first { $0.url.path == foto.path }!
        si(t.count == 3 && a.version == "1.2" && a.bloqueo == nil, "\(t.map(\.nombre)) \(String(describing: a.bloqueo))")
        let r = d.restos(a, entre: t), p = { (s: Bool) in Set(r.filter { $0.segura == s }.map { $0.url.path.replacingOccurrences(of: d.l.biblioteca.path + "/", with: "") }) }
        si(p(true) == ["Application Support/com.acme.foto", "Caches/com.acme.foto", "Preferences/com.acme.foto.plist", "Preferences/ByHost/com.acme.foto.0A1B2C3D-0000-1111-2222-333344445555.plist", "Containers/com.acme.foto", "Logs/com.acme.foto", "Saved Application State/com.acme.foto.savedState", "LaunchAgents/com.acme.foto.plist"], "\(p(true))")
        si(p(false) == ["Application Support/Foto", "Application Support/Acme", "Caches/com.acme.foto.ayuda", "Logs/Foto"], "\(p(false))"); si(r.allSatisfy { !$0.motivo.isEmpty })
        si(r.first { $0.clase.hasPrefix("Contenedor") }?.tamano == nil && r.first { $0.clase == "Datos de la app" }?.tamano == 4)
        // La otra app no pierde lo suyo ni al revés.
        let pro = t.first { $0.nombre == "Foto Pro" }!, rp = d.restos(pro, entre: t)
        si(Set(rp.filter(\.segura).map(\.url.lastPathComponent)) == ["com.acme.foto.pro", "com.acme.foto.pro.plist"] && !rp.contains { $0.url.lastPathComponent == "com.acme.foto" }, "\(rp.map(\.url.lastPathComponent))")
    }
    Banco.prueba("lo compartido y las copias dobles salen sin marcar") { c in
        c.app("Uno", "com.acme.uno"); c.app("Dos", "com.acme.dos"); pon(c, ["Group Containers/group.com.acme.uno/", "Group Containers/group.com.acme.comun/", "Group Containers/EQUIPO1234.com.acme.uno/", "Group Containers/EQUIPO1234.suite/", "Group Containers/group.ajeno/", "Caches/com.acme.uno/x"])
        let d = c.desinstalador(grupos: ["Uno": ["group.com.acme.uno", "group.com.acme.comun", "EQUIPO1234.suite"], "Dos": ["group.com.acme.comun"]])
        var t = d.instaladas(); let a = t.first { $0.nombre == "Uno" }!
        var r = d.restos(a, entre: t); func de(_ n: String) -> Resto? { r.first { $0.url.lastPathComponent == n } }
        si(de("group.com.acme.uno")?.segura == true && de("EQUIPO1234.com.acme.uno")?.segura == true); si(de("group.com.acme.comun")?.segura == false && de("group.com.acme.comun")!.motivo.contains("Dos")); si(de("EQUIPO1234.suite")?.segura == false && de("group.ajeno") == nil)
        c.app("Uno", "com.acme.uno", en: "Aplicaciones/Copias"); t = d.instaladas(); si(t.count == 3); r = d.restos(a, entre: t); si(!r.isEmpty && r.allSatisfy { !$0.segura }, "con otra copia nada es seguro")
    }
    Banco.prueba("enlaces: el de un resto se avisa y una Biblioteca desviada no se recorre") { c in
        c.app("Uno", "com.acme.uno"); c.archivo("fuera/com.acme.uno/valioso.txt"); c.carpeta("Biblioteca/Caches")
        symlink(c.u("fuera/com.acme.uno").path, c.u("Biblioteca/Caches/com.acme.uno").path); symlink(c.u("fuera").path, c.u("Biblioteca/Logs").path)
        let d = c.desinstalador(), t = d.instaladas(), r = d.restos(t[0], entre: t)
        si(r.count == 1 && !r[0].segura && r[0].motivo.contains("enlace"), "\(r)"); let antes = c.huella(c.u("fuera"))
        let x = c.motor.desinstalar((t[0].url, t[0].inodo), restos: [(r[0].url, r[0].inodo), (c.u("Biblioteca/Logs/com.acme.uno"), nil)], biblioteca: d.l.biblioteca)
        si(x.fallos.count == 1 && x.pasos.count == 2 && c.huella(c.u("fuera")) == antes, "\(x.fallos)")
    }
    Banco.prueba("bloquea sistema, propia, enlaces y extensiones; avisa de lo demás") { c in
        c.app("Vitral", "es.miarchivos.app"); c.app("Calculadora", "com.apple.calculator"); c.app("Red", "com.acme.red"); c.archivo("Aplicaciones/Red.app/Contents/Library/SystemExtensions/x.systemextension/a")
        c.app("Tienda", "com.acme.tienda"); c.archivo("Aplicaciones/Tienda.app/Contents/_MASReceipt/receipt"); c.app("Páginas", "com.apple.paginas"); c.archivo("Aplicaciones/Páginas.app/Contents/_MASReceipt/receipt")
        let bar = c.app("Barril", "com.acme.barril"); c.carpeta("Caskroom/barril-app/1.0"); symlink(bar.path, c.u("Caskroom/barril-app/1.0/Barril.app").path)
        c.app("Suite", "com.acme.suite", en: "Aplicaciones/Suite", extra: ["SMPrivilegedExecutables": ["com.acme.ayuda": "x"]]); c.archivo("Aplicaciones/Suite/Uninstall Suite.app/Contents/x"); c.archivo("BibliotecaMac/PrivilegedHelperTools/com.acme.ayuda"); c.archivo("BibliotecaMac/LaunchDaemons/com.acme.suite.plist")
        c.app("Cerrada", "com.acme.cerrada"); chmod(c.u("Aplicaciones/Cerrada.app").path, 0o555); symlink(bar.path, c.u("Aplicaciones/Atajo.app").path); c.app("Sin id", nil)
        let t = c.desinstalador().instaladas(); func a(_ n: String) -> AppInstalada { t.first { $0.nombre == n }! }
        si(a("Vitral").bloqueo != nil && a("Calculadora").bloqueo == "Es parte de macOS." && a("Red").bloqueo!.contains("extensión") && a("Cerrada").bloqueo!.contains("administrador") && a("Atajo").bloqueo!.contains("enlace"))
        si(a("Tienda").appStore && a("Tienda").bloqueo == nil && a("Páginas").bloqueo == nil); si(a("Barril").cask == "barril-app" && a("Barril").avisos.contains { $0.contains("brew uninstall --cask barril-app") })
        si(a("Suite").bloqueo == nil && a("Suite").avisos.count == 2 && a("Suite").avisos[0].contains("com.acme.ayuda") && a("Suite").avisos[0].contains("com.acme.suite.plist"), "\(a("Suite").avisos)")
        pon(c, ["Application Support/Sin id/x", "Preferences/.plist"]); let r = c.desinstalador().restos(a("Sin id"), entre: t); si(r.count == 1 && !r[0].segura, "sin identificador nada es seguro")
        chmod(c.u("Aplicaciones/Cerrada.app").path, 0o755)
    }
    Banco.prueba("todo a la Papelera y ⌘Z lo devuelve idéntico") { c in
        c.app("Uno", "com.acme.uno"); c.archivo("Aplicaciones/Uno.app/Contents/bloqueado"); pon(c, ["Application Support/com.acme.uno/ñ/x", "Preferences/com.acme.uno.plist", "Caches/com.acme.uno/c", "Caches/com.acme.dos/c"])
        let d = c.desinstalador(), t = d.instaladas(), r = d.restos(t[0], entre: t), antes = c.huella(c.u("Biblioteca")) + c.huella(c.u("Aplicaciones"))
        let x = c.motor.desinstalar((t[0].url, t[0].inodo), restos: r.map { ($0.url, $0.inodo) }, biblioteca: d.l.biblioteca)
        si(x.fallos.isEmpty && x.pasos.count == 4 && c.nombres("Aplicaciones").isEmpty && c.nombres("Biblioteca/Caches") == ["com.acme.dos"])
        si(c.motor.deshacer(x.pasos).fallos.isEmpty && c.huella(c.u("Biblioteca")) + c.huella(c.u("Aplicaciones")) == antes)
    }
    Banco.prueba("fallos: sin la app no toca los restos; a mitad, lo hecho se puede deshacer") { c in
        c.app("Uno", "com.acme.uno"); pon(c, ["Application Support/com.acme.uno/x", "Caches/com.acme.uno/c", "Preferences/com.acme.uno.plist"])
        let d = c.desinstalador(), t = d.instaladas(), r = d.restos(t[0], entre: t).map { (url: $0.url, id: $0.inodo) }, a = (url: t[0].url, id: t[0].inodo), antes = c.huella(c.u("Biblioteca")) + c.huella(c.u("Aplicaciones"))
        c.papelera.falla = true; var x = c.motor.desinstalar(a, restos: r, biblioteca: d.l.biblioteca); c.papelera.falla = false
        si(x.fallos.count == 1 && x.pasos.isEmpty && c.huella(c.u("Biblioteca")) + c.huella(c.u("Aplicaciones")) == antes)
        si(c.motor.desinstalar((a.url, (a.id ?? 0) + 1), restos: r, biblioteca: d.l.biblioteca).pasos.isEmpty, "si la app cambió, nada")
        // Un resto que no se deja mover y otro que ya no está.
        chmod(c.u("Biblioteca/Caches").path, 0o555)
        x = c.motor.desinstalar(a, restos: r + [(c.u("Biblioteca/Caches/no está"), nil), (c.u("Biblioteca/Caches"), nil), (c.archivo("ajeno.txt"), nil)], biblioteca: d.l.biblioteca); chmod(c.u("Biblioteca/Caches").path, 0o755)
        si(x.fallos.count == 4 && x.pasos.count == 3 && c.hay("ajeno.txt") && c.hay("Biblioteca/Caches/com.acme.uno/c"), "\(x.fallos.map(\.error.texto)) \(x.pasos.count)")
        si(c.motor.deshacer(x.pasos).fallos.isEmpty && c.huella(c.u("Biblioteca")) + c.huella(c.u("Aplicaciones")) == antes, "deshacer lo parcial")
        si(c.motor.desinstalar((c.u("ajeno.txt"), nil), restos: [], biblioteca: d.l.biblioteca).fallos.count == 1, "solo apps")
        let j = Trabajo(); j.cancelar(); si(c.motor.desinstalar(a, restos: r, biblioteca: d.l.biblioteca, trabajo: j).cancelado && c.hay("Aplicaciones/Uno.app"))
    }
}
