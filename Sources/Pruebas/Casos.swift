import Darwin
import Foundation
import Nucleo

private func si(_ c: Bool, _ q: @autoclosure () -> String = "", linea: Int = #line) { Banco.si(c, q(), linea: linea) }

func pruebasCopiar() {
    print("Copiar y mover")
    for sinClonar in [false, true] {
        Banco.prueba("copia un árbol idéntico\(sinClonar ? ", dato a dato" : ", con clones")") { c in
            c.motor.ganchos.sinClonar = sinClonar
            c.archivo("a/Ñandú/Canción 🎵.txt", "música"); c.archivo("a/.oculto"); c.archivo("a/vacío.txt", ""); c.carpeta("a/nada")
            chmod(c.u("a/.oculto").path, 0o640); chmod(c.u("a/nada").path, 0o555)
            symlink("Ñandú", c.u("a/enlace").path); symlink("/no/existe", c.u("a/roto").path); symlink("..", c.u("a/bucle").path)
            try Etiquetas.poner(["Rojo"], en: c.u("a/vacío.txt"))
            let f = Date(timeIntervalSince1970: 1_000_000_000)
            for p in ["a/.oculto", "a/Ñandú", "a"] { try FileManager.default.setAttributes([.modificationDate: f, .creationDate: f], ofItemAtPath: c.u(p).path) }
            c.carpeta("b")
            let antes = c.huella(c.u("a")), r = c.motor.copiar([c.u("a")], a: c.u("b"), resolver: c.nunca)
            si(r.fallos.isEmpty && !r.cancelado, "\(r.fallos)")
            for f in ["ñ".precomposedStringWithCanonicalMapping, "ñ".decomposedStringWithCanonicalMapping] {
                let o = c.dir.path + "/" + f + "1"; close(open(o, O_CREAT | O_WRONLY, 0o600))
                let e = try Listado.leer(c.dir, ocultos: false).first { $0.nombre.utf8.elementsEqual((f + "1").utf8) }
                si(e != nil); _ = c.motor.copiar([e!.url], a: c.u("b"), resolver: c.nunca)
                si(c.nombres("b").contains { $0.utf8.elementsEqual((f + "1").utf8) }, "conserva los bytes del nombre"); unlink(o); unlink(c.dir.path + "/b/" + f + "1")
            }
            si(c.huella(c.u("b/a")) == antes, "copia distinta"); si(c.huella(c.u("a")) == antes, "origen intacto")
            si(Etiquetas.leer(c.u("b/a/vacío.txt")) == ["Rojo"], "etiqueta")
            for p in ["b/a/.oculto", "b/a/Ñandú", "b/a"] {
                let x = try FileManager.default.attributesOfItem(atPath: c.u(p).path)
                si(x[.modificationDate] as? Date == f, "fecha de \(p): \(x[.modificationDate]!)"); si(x[.creationDate] as? Date == f, "creación de \(p): \(x[.creationDate]!)")
            }
        }
        Banco.prueba("un paquete .app va entero\(sinClonar ? ", dato a dato" : "")") { c in
            c.motor.ganchos.sinClonar = sinClonar
            c.archivo("X.app/Contents/MacOS/X", "bin"); chmod(c.u("X.app/Contents/MacOS/X").path, 0o755); c.archivo("X.app/Contents/Info.plist", "<plist/>")
            symlink("MacOS/X", c.u("X.app/Contents/atajo").path); c.carpeta("d")
            let h = c.huella(c.u("X.app"))
            let r = c.motor.copiar([c.u("X.app")], a: c.u("d"), resolver: c.nunca)
            si(r.pasos.count == 1); si(c.huella(c.u("d/X.app")) == h)
        }
        Banco.prueba("copia elementos bloqueados y con ACL que prohíbe borrar\(sinClonar ? ", dato a dato" : "")") { c in
            c.motor.ganchos.sinClonar = sinClonar
            c.archivo("b.txt"); chflags(c.u("b.txt").path, UInt32(UF_IMMUTABLE)); c.archivo("doc/x.txt"); c.carpeta("d")
            si(Banco.orden("/bin/chmod", ["+a", "everyone deny delete", c.u("doc").path]).0 == 0)
            let r = c.motor.copiar([c.u("b.txt"), c.u("doc")], a: c.u("d"), resolver: c.nunca)
            si(r.fallos.isEmpty, "\(r.fallos)"); si(c.lee("d/b.txt") == "hola"); si(c.lee("d/doc/x.txt") == "hola")
            si(Disco.info(c.u("d/b.txt"))!.st_flags & UInt32(UF_IMMUTABLE) != 0, "sigue bloqueado")
            Banco.orden("/bin/chmod", ["-RN", c.dir.path])
        }
    }
    Banco.prueba("un enlace se copia como enlace, no lo que apunta") { c in
        c.archivo("real/x.txt"); symlink(c.u("real").path, c.u("l").path); c.carpeta("d")
        _ = c.motor.copiar([c.u("l")], a: c.u("d"), resolver: c.nunca)
        si(c.huella(c.u("d/l")).hasPrefix("l→"))
        _ = c.motor.enviarAPapelera([c.u("l")]); si(c.lee("real/x.txt") == "hola", "la Papelera se llevó solo el enlace")
    }
    Banco.prueba("mueve en el mismo disco") { c in
        c.archivo("a/x.txt"); c.carpeta("d"); let h = c.huella(c.u("a"))
        let r = c.motor.mover([c.u("a")], a: c.u("d"), resolver: c.nunca)
        si(r.fallos.isEmpty); si(!c.hay("a")); si(c.huella(c.u("d/a")) == h)
    }
    Banco.prueba("mover donde ya está no hace nada; copiar ahí duplica") { c in
        c.archivo("informe.tar.gz"); c.archivo("v1.0/x"); let h = c.todo()
        si(c.motor.mover([c.u("informe.tar.gz")], a: c.dir, resolver: c.nunca).pasos.isEmpty); si(c.todo() == h)
        for _ in 0..<2 { _ = c.motor.copiar([c.u("informe.tar.gz"), c.u("v1.0")], a: c.dir, resolver: c.nunca) }
        si(c.nombres("") .isSuperset(of: ["informe copia.tar.gz", "informe copia 2.tar.gz", "v1.0 copia", "v1.0 copia 2"]), "\(c.nombres(""))")
    }
    Banco.prueba("no mete una carpeta dentro de sí misma, ni a través de un enlace") { c in
        c.archivo("a/b/x"); symlink(c.u("a/b").path, c.u("atajo").path); let h = c.todo()
        for d in ["a", "a/b", "atajo"] {
            si(c.motor.copiar([c.u("a")], a: c.u(d), resolver: c.nunca).fallos.count == 1, d); si(c.motor.mover([c.u("a")], a: c.u(d), resolver: c.nunca).fallos.count == 1, d)
        }
        si(c.todo() == h)
    }
    Banco.prueba("carpeta y un archivo suyo elegidos a la vez: se mueve una vez") { c in
        c.archivo("a/x"); c.carpeta("d")
        let r = c.motor.mover([c.u("a"), c.u("a/x")], a: c.u("d"), resolver: c.nunca)
        si(r.fallos.isEmpty && r.pasos.count == 1); si(c.lee("d/a/x") == "hola")
    }
    Banco.prueba("sin permiso en el destino: falla y no cambia nada") { c in
        c.archivo("a"); c.carpeta("d"); chmod(c.u("d").path, 0o555)
        for r in [c.motor.copiar([c.u("a")], a: c.u("d"), resolver: c.nunca), c.motor.mover([c.u("a")], a: c.u("d"), resolver: c.nunca)] { si(r.fallos.first?.error.codigo == EACCES, "\(r.fallos)"); si(r.pasos.isEmpty) }
        si(c.lee("a") == "hola"); si(c.nombres("d").isEmpty)
    }
    for sinClonar in [false, true] {
        Banco.prueba("un archivo ilegible dentro: no deja media copia\(sinClonar ? ", dato a dato" : "")") { c in
            c.motor.ganchos.sinClonar = sinClonar
            c.archivo("a/1"); c.archivo("a/2"); c.carpeta("a/cerrada"); chmod(c.u("a/cerrada").path, 0); chmod(c.u("a/2").path, 0); c.archivo("z"); c.carpeta("d")
            let r = c.motor.copiar([c.u("a"), c.u("z")], a: c.u("d"), resolver: c.nunca)
            si(r.fallos.count == 1 && r.fallos[0].error.codigo == EACCES, "\(r.fallos)"); si(c.nombres("d") == ["z"], "sigue con los demás: \(c.nombres("d"))")
        }
    }
    Banco.prueba("carpeta de origen sin permiso de escritura: mover falla intacto") { c in
        c.archivo("a/x"); c.carpeta("d"); chmod(c.u("a").path, 0o555)
        si(c.motor.mover([c.u("a/x")], a: c.u("d"), resolver: c.nunca).fallos.count == 1); si(c.lee("a/x") == "hola"); si(c.nombres("d").isEmpty)
    }
    Banco.prueba("una tubería especial no bloquea la copia") { c in
        c.archivo("a/x"); mkfifo(c.u("a/tubo").path, 0o600); c.carpeta("d"); c.motor.ganchos.sinClonar = true
        let r = c.motor.copiar([c.u("a")], a: c.u("d"), resolver: c.nunca); si(r.fallos.count == 1); si(c.nombres("d").isEmpty)
    }
    Banco.prueba("el origen o el destino han desaparecido") { c in
        c.carpeta("d"); c.archivo("a")
        si(c.motor.copiar([c.u("no")], a: c.u("d"), resolver: c.nunca).fallos.count == 1); si(c.motor.mover([c.u("a")], a: c.u("nada"), resolver: c.nunca).fallos.count == 1); si(c.hay("a"))
    }
    Banco.prueba("el motor de pruebas no toca nada fuera de su carpeta") { c in
        c.archivo("a"); let fuera = URL(fileURLWithPath: "/private/tmp")
        si(c.motor.copiar([c.u("a")], a: fuera, resolver: c.nunca).fallos.first?.error.codigo == EPERM); si(c.motor.crearCarpeta(en: fuera).fallos.count == 1)
        si(c.motor.enviarAPapelera([URL(fileURLWithPath: "/private/tmp/x")]).fallos.first?.error.codigo == EPERM)
        symlink("/private/tmp", c.u("salida").path); si(c.motor.copiar([c.u("a")], a: c.u("salida"), resolver: c.nunca).fallos.first?.error.codigo == EPERM, "ni por un enlace")
    }
}

func pruebasConflictos() {
    print("Nombres repetidos")
    for mover in [false, true] {
        let que = mover ? "mover" : "copiar"
        func op(_ c: Caja, _ o: [URL], _ d: URL, _ r: @escaping Motor.Resolver) -> Resultado { mover ? c.motor.mover(o, a: d, resolver: r) : c.motor.copiar(o, a: d, resolver: r) }
        Banco.prueba("\(que): omitir y cancelar no cambian nada") { c in
            c.archivo("a.txt", "nuevo"); c.archivo("d/a.txt", "viejo"); let h = c.todo()
            si(op(c, [c.u("a.txt")], c.u("d"), c.responde(.omitir)).omitidos == 1); si(c.todo() == h)
            si(op(c, [c.u("a.txt")], c.u("d"), c.responde(.cancelar)).cancelado); si(c.todo() == h); si(c.preguntas == 2)
        }
        Banco.prueba("\(que): conservar ambos") { c in
            c.archivo("a.txt", "nuevo"); c.archivo("d/a.txt", "viejo"); c.archivo("d/a 2.txt", "otro")
            let r = op(c, [c.u("a.txt")], c.u("d"), c.responde(.conservarAmbos)); si(r.finales.first?.lastPathComponent == "a 3.txt")
            si(c.lee("d/a.txt") == "viejo" && c.lee("d/a 2.txt") == "otro" && c.lee("d/a 3.txt") == "nuevo"); si(c.hay("a.txt") != mover)
        }
        Banco.prueba("\(que): reemplazar deja lo anterior en la Papelera y se deshace") { c in
            c.archivo("a/x", "nuevo"); c.archivo("d/a/y", "viejo"); let h = c.huella(c.u("d")), o = c.huella(c.u("a"))
            let r = op(c, [c.u("a")], c.u("d"), c.responde(.reemplazar)); si(r.fallos.isEmpty)
            si(c.lee("d/a/x") == "nuevo" && !c.hay("d/a/y"), "no mezcla carpetas")
            guard case let .papelera(_, t, _)? = r.pasos.first else { si(false, "sin paso de Papelera"); return }
            si((try? Disco.hijos(t)) == ["y"])
            let v = c.motor.deshacer(r.pasos); si(v.fallos.isEmpty, "\(v.fallos)"); si(c.huella(c.u("d")) == h); si(c.huella(c.u("a")) == o)
            let w = c.motor.deshacer(v.inversos); si(w.fallos.isEmpty); si(c.lee("d/a/x") == "nuevo" && !c.hay("d/a/y"), "rehacer")
        }
        Banco.prueba("\(que): si la Papelera falla, no se reemplaza") { c in
            c.archivo("a", "nuevo"); c.archivo("d/a", "viejo"); c.papelera.falla = true
            let r = op(c, [c.u("a")], c.u("d"), c.responde(.reemplazar)); si(r.fallos.count == 1); si(c.lee("a") == "nuevo" && c.lee("d/a") == "viejo")
        }
        Banco.prueba("\(que): alguien crea el archivo justo antes de terminar") { c in
            c.archivo("a", "mío"); c.carpeta("d"); c.motor.ganchos.antesDeColocar = { try! Data("ajeno".utf8).write(to: $0) }
            let r = op(c, [c.u("a")], c.u("d"), c.nunca); si(r.fallos.first?.error.codigo == EEXIST); si(c.lee("d/a") == "ajeno" && c.lee("a") == "mío")
        }
        Banco.prueba("\(que): alguien ocupa el sitio mientras se reemplaza") { c in
            c.archivo("a", "mío"); c.archivo("d/a", "viejo"); c.motor.ganchos.antesDeColocar = { try! Data("ajeno".utf8).write(to: $0) }
            let r = op(c, [c.u("a")], c.u("d"), c.responde(.reemplazar)); si(r.fallos.count == 1); si(c.lee("d/a") == "ajeno" && c.lee("a") == "mío")
            guard case let .papelera(_, t, _)? = r.pasos.first else { si(false, "lo viejo debe seguir localizable"); return }
            si((try? String(contentsOf: t, encoding: .utf8)) == "viejo")
        }
        Banco.prueba("\(que): no reemplaza una carpeta que contiene el original") { c in
            c.archivo("a/a/x"); let h = c.todo()
            si(op(c, [c.u("a/a")], c.dir, c.responde(.reemplazar)).fallos.count == 1); si(c.todo() == h)
        }
        Banco.prueba("\(que): choca aunque cambien mayúsculas o la forma de las tildes") { c in
            c.archivo("o/CANCIÓN.txt", "nuevo"); c.archivo("d/" + "canción.txt".decomposedStringWithCanonicalMapping, "viejo")
            _ = op(c, [c.u("o/CANCIÓN.txt")], c.u("d"), c.responde(.omitir)); si(c.preguntas == 1); si(c.lee("d/canción.txt") == "viejo")
        }
    }
    Banco.prueba("nombre de 255 bytes: conservar ambos lo recorta") { c in
        let n = String(repeating: "ñ", count: 125) + ".txt"
        c.archivo(n, "nuevo"); c.archivo("d/" + n, "viejo")
        let r = c.motor.copiar([c.u(n)], a: c.u("d"), resolver: c.responde(.conservarAmbos)); si(r.fallos.isEmpty, "\(r.fallos)"); si(c.nombres("d").count == 2); si(c.lee("d/" + n) == "viejo")
    }
}

func pruebasCancelar() {
    print("Cancelar")
    Banco.prueba("a mitad de un archivo grande: sin restos y original intacto") { c in
        c.grande("a/g", 96); c.archivo("a/x"); c.carpeta("d"); c.motor.ganchos.sinClonar = true
        let h = c.huella(c.u("a")), t = Trabajo(); var visto = 0.0
        // Vigila el progreso desde otro hilo: el disco copia 96 MB en menos tiempo del que tarda un aviso.
        let fin = DispatchSemaphore(value: 0)
        Thread.detachNewThread { while !t.cancelado { let f = t.progreso.fraccion; if f > 0.05 { visto = f; t.cancelar() }; usleep(200) }; fin.signal() }
        defer { t.cancelar(); fin.wait() }
        let r = c.motor.copiar([c.u("a")], a: c.u("d"), trabajo: t, resolver: c.nunca)
        si(r.cancelado); si(visto > 0 && visto < 1, "canceló al \(visto)"); si(r.pasos.isEmpty); si(c.nombres("d").isEmpty, "\(c.nombres("d"))"); si(c.huella(c.u("a")) == h)
    }
    Banco.prueba("entre elementos: lo ya copiado queda y se puede deshacer") { c in
        for i in 1...3 { c.archivo("\(i)") }; c.carpeta("d"); let t = Trabajo()
        c.motor.ganchos.trasCopiar = { _ in if c.nombres("d").contains("1") { t.cancelar() } }
        let r = c.motor.copiar([c.u("1"), c.u("2"), c.u("3")], a: c.u("d"), trabajo: t, resolver: c.nunca)
        si(r.cancelado); si(c.nombres("d") == ["1"], "\(c.nombres("d"))"); si(c.motor.deshacer(r.pasos).fallos.isEmpty); si(c.nombres("d").isEmpty)
    }
    Banco.prueba("renombrar en lote cancelado: vuelve todo atrás") { c in
        for i in 0..<50 { c.archivo("f\(i)") }; let h = c.todo(), t = Trabajo()
        t.alProgresar = { if $0.hecho > 0 { t.cancelar() } }
        c.motor.ganchos.antesDeColocar = nil
        let r = c.motor.renombrarLote((0..<50).map { i in (c.u("f\(i)"), "g\(i)") }, trabajo: t)
        if r.cancelado { si(c.todo() == h) } else { si(c.hay("g49")) }
        let t2 = Trabajo(); t2.cancelar(); let h2 = c.todo(); si(c.motor.renombrarLote([(c.u(r.cancelado ? "f0" : "g0"), "z")], trabajo: t2).cancelado); si(c.todo() == h2)
    }
    Banco.prueba("comprimir y descomprimir") { c in
        c.grande("a/g", 64); c.carpeta("d"); let h = c.huella(c.u("a")), t = Trabajo()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.15) { t.cancelar() }
        let r = c.motor.comprimir([c.u("a")], en: c.dir, trabajo: t); si(r.cancelado); si(!c.hay("a.zip")); si(c.huella(c.u("a")) == h)
        si(c.motor.comprimir([c.u("a")], en: c.u("d")).fallos.isEmpty)
        let t2 = Trabajo(); DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { t2.cancelar() }
        let z = c.motor.descomprimir(c.u("d/a.zip"), trabajo: t2); si(z.cancelado, "terminó antes"); si(c.nombres("d") == ["a.zip"], "\(c.nombres("d"))")
    }
}

func pruebasRenombrar() {
    print("Renombrar")
    Banco.prueba("nombres no válidos") { c in
        c.archivo("a"); let h = c.todo()
        for n in ["", "  ", ".", "..", "x/y", "x:y", String(repeating: "a", count: 256)] { si(c.motor.renombrar(c.u("a"), a: n).fallos.count == 1, n) }
        si(c.todo() == h)
    }
    Banco.prueba("tildes, emojis, mayúsculas y forma de las tildes") { c in
        c.archivo("a"); var act = "a"
        for n in ["Ünïcödé 👩‍👩‍👧 ñ.txt", "canción", "CANCIÓN", "-rf *", "nueva\nlínea"] {
            let r = c.motor.renombrar(c.u(act), a: n); si(r.fallos.isEmpty, "\(n): \(r.fallos)"); act = n
            si(c.nombres("").contains { $0.utf8.elementsEqual(n.utf8) }, "quedó \(c.nombres(""))")
        }
        si(c.lee(act) == "hola")
    }
    Banco.prueba("no pisa otro archivo, ni si es un enlace duro al mismo") { c in
        c.archivo("a", "1"); c.archivo("b", "2"); link(c.u("a").path, c.u("a2").path); let h = c.todo()
        si(c.motor.renombrar(c.u("a"), a: "b").fallos.first?.error.codigo == EEXIST); si(c.motor.renombrar(c.u("a"), a: "a2").fallos.count == 1); si(c.todo() == h)
    }
    Banco.prueba("lote: intercambio, cadena y deshacer") { c in
        for x in ["a", "b", "1", "2", "3"] { c.archivo(x, x) }; let h = c.todo()
        let r = c.motor.renombrarLote([(c.u("a"), "b"), (c.u("b"), "a"), (c.u("1"), "2"), (c.u("2"), "3"), (c.u("3"), "4")]); si(r.fallos.isEmpty, "\(r.fallos)")
        si(c.lee("a") == "b" && c.lee("b") == "a" && c.lee("2") == "1" && c.lee("3") == "2" && c.lee("4") == "3"); si(!c.hay("1"))
        let v = c.motor.deshacer(r.pasos); si(v.fallos.isEmpty); si(c.todo() == h); si(c.motor.deshacer(v.inversos).fallos.isEmpty); si(c.lee("4") == "3")
    }
    Banco.prueba("lote: un choque o repetido no deja nada a medias") { c in
        for x in ["a", "b", "c", "ocupado"] { c.archivo(x, x) }; let h = c.todo()
        si(c.motor.renombrarLote([(c.u("a"), "x"), (c.u("b"), "y"), (c.u("c"), "ocupado")]).fallos.count == 1); si(c.todo() == h)
        si(c.motor.renombrarLote([(c.u("a"), "x"), (c.u("b"), "X")]).fallos.count == 1); si(c.todo() == h)
    }
    Banco.prueba("vista previa: numerar, reemplazar, añadir y avisos") { c in
        let e = ["Foto uno.jpg", "foto dos.JPG", ".perfil", "sin ext"].map { (c.archivo($0), false) } + [(c.carpeta("v1.2"), true)]; c.archivo("nota dos.JPG")
        var r = Regla(); r.modo = .formato; r.base = "Viaje"; r.desde = 9; r.cifras = 2
        si(Lote.previa(e, regla: r).map(\.despues) == ["Viaje 09.jpg", "Viaje 10.JPG", "Viaje 11", "Viaje 12", "Viaje 13"], "\(Lote.previa(e, regla: r).map(\.despues))")
        r.modo = .reemplazar; r.buscar = "FOTO"; r.poner = "nota"; let p = Lote.previa(e, regla: r)
        si(p[0].despues == "nota uno.jpg" && p[0].problema == nil); si(p[1].problema == "Ya existe en la carpeta")
        r.buscar = "foto uno"; r.poner = "foto dos"; si(Lote.previa([e[0], e[1]], regla: r).allSatisfy { $0.problema == "Nombre repetido" }, "«foto dos.jpg» y «foto dos.JPG» son el mismo nombre para el disco")
        r.modo = .anadir; r.texto = "/"; si(Lote.previa([e[0]], regla: r)[0].problema != nil)
    }
}

func pruebasDeshacer() {
    print("Deshacer y rehacer")
    Banco.prueba("copiar, mover, renombrar, crear carpeta y Papelera, encadenados") { c in
        let h = Historial(); c.archivo("a/x"); c.archivo("b"); c.carpeta("d")
        func foto() -> String { ["a", "b", "d", "n", "c2", "carpeta sin título"].map { c.huella(c.u($0)) }.joined(separator: "|") }
        var fotos = [foto()]
        for (n, r) in [("copiar", { c.motor.copiar([c.u("a"), c.u("b")], a: c.u("d"), resolver: c.nunca) }), ("mover", { c.motor.mover([c.u("b")], a: c.u("a"), resolver: c.nunca) }), ("renombrar", { c.motor.renombrar(c.u("a"), a: "n") }),
                       ("crear", { c.motor.crearCarpeta(en: c.dir) }), ("papelera", { c.motor.enviarAPapelera([c.u("d"), c.u("n")]) })] as [(String, () -> Resultado)] { let x = r(); si(x.fallos.isEmpty, "\(n) \(x.fallos)"); h.anotar(n, x.pasos); fotos.append(foto()) }
        for vuelta in 0..<2 {
            for i in stride(from: 4, through: 0, by: -1) { let e = h.sacar(rehacer: false)!; let v = c.motor.deshacer(e.pasos); si(v.fallos.isEmpty, "\(e.nombre) \(v.fallos)"); h.cerrar(e, v, rehacer: false); si(foto() == fotos[i], "deshacer \(e.nombre), vuelta \(vuelta)") }
            for i in 1...5 { let e = h.sacar(rehacer: true)!; let v = c.motor.deshacer(e.pasos); si(v.fallos.isEmpty, "\(e.nombre) \(v.fallos)"); h.cerrar(e, v, rehacer: true); si(foto() == fotos[i], "rehacer \(e.nombre)") }
        }
    }
    Banco.prueba("si el sitio original está ocupado, no pisa y queda pendiente") { c in
        c.archivo("a", "mío"); c.carpeta("d"); let r = c.motor.mover([c.u("a")], a: c.u("d"), resolver: c.nunca); c.archivo("a", "ajeno")
        let v = c.motor.deshacer(r.pasos); si(v.fallos.count == 1 && v.pendientes == r.pasos); si(c.lee("a") == "ajeno" && c.lee("d/a") == "mío")
    }
    Banco.prueba("si otro archivo ocupa el lugar de la copia, no lo toca") { c in
        c.archivo("a"); c.carpeta("d"); let r = c.motor.copiar([c.u("a")], a: c.u("d"), resolver: c.nunca)
        try FileManager.default.removeItem(at: c.u("d/a")); c.archivo("relleno"); c.archivo("d/a", "ajeno")
        si(c.motor.deshacer(r.pasos).fallos.count == 1); si(c.lee("d/a") == "ajeno")
    }
    Banco.prueba("deshacer una copia que se editó después: va a la Papelera, no se pierde") { c in
        c.archivo("a"); c.carpeta("d"); let r = c.motor.copiar([c.u("a")], a: c.u("d"), resolver: c.nunca)
        let f = try FileHandle(forWritingTo: c.u("d/a")); f.seekToEndOfFile(); f.write(Data("!".utf8)); try f.close()
        let v = c.motor.deshacer(r.pasos); guard case let .papelera(_, t, _)? = v.inversos.first else { si(false, "\(v)"); return }
        si((try? String(contentsOf: t, encoding: .utf8)) == "hola!")
    }
    Banco.prueba("la Papelera falla o el elemento está bloqueado") { c in
        c.archivo("a"); c.papelera.falla = true; si(c.motor.enviarAPapelera([c.u("a")]).fallos.count == 1); si(c.hay("a")); c.papelera.falla = false
        chflags(c.u("a").path, UInt32(UF_IMMUTABLE)); si(c.motor.enviarAPapelera([c.u("a")]).fallos.count == 1); si(c.lee("a") == "hola")
    }
}

func pruebasComprimir() {
    print("Comprimir y descomprimir")
    Banco.prueba("ida y vuelta con tildes, emojis, enlaces y permisos; sin pisar nada") { c in
        c.archivo("Año/ñ 🎉.txt", "é"); symlink("ñ 🎉.txt", c.u("Año/enlace").path); c.archivo("Año/x.sh"); chmod(c.u("Año/x.sh").path, 0o755); c.archivo("-raro")
        let h = c.huella(c.u("Año"))
        let r = c.motor.comprimir([c.u("Año")], en: c.dir); si(r.finales.first?.lastPathComponent == "Año.zip", "\(r)")
        let x = c.motor.descomprimir(c.u("Año.zip")); si(x.finales.first?.lastPathComponent == "Año 2", "\(x)"); si(c.huella(c.u("Año 2")) == h, c.huella(c.u("Año 2")))
        for n in ["Archivo.zip", "Archivo 2.zip"] { si(c.motor.comprimir([c.u("Año"), c.u("-raro")], en: c.dir).finales.first?.lastPathComponent == n) }
        let y = c.motor.descomprimir(c.u("Archivo.zip")); si(y.finales.first?.lastPathComponent == "Archivo", "\(y)"); si(c.huella(c.u("Archivo/Año")) == h); si(c.lee("Archivo/-raro") == "hola")
        si(c.motor.deshacer(y.pasos).fallos.isEmpty); si(!c.hay("Archivo"))
    }
    Banco.prueba("archivos maliciosos no escriben fuera") { c in
        let py = """
        import zipfile,sys,stat,tarfile,io
        d=sys.argv[1]
        z=zipfile.ZipFile(d+'/sube.zip','w'); z.writestr('ok.txt','1'); z.writestr('../fuera1.txt','mal'); z.close()
        z=zipfile.ZipFile(d+'/abs.zip','w'); z.writestr('ok.txt','1'); z.writestr(d+'/../fuera2.txt','mal'); z.close()
        z=zipfile.ZipFile(d+'/enlace.zip','w'); i=zipfile.ZipInfo('l'); i.create_system=3; i.external_attr=(stat.S_IFLNK|0o777)<<16; z.writestr(i,'..'); z.writestr('l/fuera3.txt','mal'); z.close()
        t=tarfile.open(d+'/t.tar','w'); i=tarfile.TarInfo('../fuera4.txt'); i.size=3; t.addfile(i,io.BytesIO(b'mal')); t.close()
        """
        c.carpeta("m"); si(Banco.orden("/usr/bin/python3", ["-c", py, c.u("m").path]).0 == 0)
        for n in ["sube.zip", "abs.zip", "enlace.zip", "t.tar"] { _ = c.motor.descomprimir(c.u("m/" + n)) }
        si(!c.nombres("").contains { $0.hasPrefix("fuera") }, "\(c.nombres(""))"); si(!c.nombres("m").contains { $0.hasPrefix("fuera") }, "\(c.nombres("m"))")
    }
    Banco.prueba("lo de solo lectura también conserva la marca de descarga") { c in
        let py = """
        import tarfile,io,sys
        t=tarfile.open(sys.argv[1],'w')
        def f(n,m,ty=None):
            i=tarfile.TarInfo(n); i.mode=m; i.uid=501; i.gid=20
            if ty: i.type=ty; t.addfile(i)
            else: i.size=2; t.addfile(i,io.BytesIO(b'ab'))
        f('X.app',0o555,tarfile.DIRTYPE); f('X.app/bin',0o555); f('X.app/nada',0); f('X.app/cerrada',0,tarfile.DIRTYPE); f('X.app/suid',0o6755)
        t.close()
        """
        si(Banco.orden("/usr/bin/python3", ["-c", py, c.u("d.tar").path]).0 == 0)
        let q = Array("0083;0;Prueba;".utf8), k = "com.apple.quarantine"; setxattr(c.u("d.tar").path, k, q, q.count, 0, 0)
        let x = c.motor.descomprimir(c.u("d.tar")); si(x.fallos.isEmpty && x.finales.count == 1, "\(x.fallos)")
        for (n, m) in [("X.app", 0o555), ("X.app/bin", 0o555), ("X.app/nada", 0), ("X.app/cerrada", 0), ("X.app/suid", 0o755)] as [(String, mode_t)] {
            let modo = Disco.info(c.u(n)).map { $0.st_mode & 0o7777 } ?? 0o7777
            si(modo == m, "\(n) queda con permisos \(String(modo, radix: 8))")
            chmod(c.u(n).path, 0o700); si(getxattr(c.u(n).path, k, nil, 0, 0, 0) == q.count, "\(n) sin marca")
        }
    }
    Banco.prueba("enlaces duros a archivos de fuera") { c in
        c.archivo("victima.txt", "intacto"); c.carpeta("m")
        let py = """
        import tarfile,io,sys
        for n,l in [('rel','../../victima.txt'),('abs',sys.argv[2])]:
            t=tarfile.open(sys.argv[1]+'/'+n+'.tar','w'); i=tarfile.TarInfo('d/h'); i.type=tarfile.LNKTYPE; i.linkname=l; t.addfile(i)
            i=tarfile.TarInfo('d/h'); i.size=3; t.addfile(i,io.BytesIO(b'mal')); t.close()
        """
        si(Banco.orden("/usr/bin/python3", ["-c", py, c.u("m").path, c.u("victima.txt").path]).0 == 0)
        for n in ["rel", "abs"] { _ = c.motor.descomprimir(c.u("m/\(n).tar")) }
        si(c.lee("victima.txt") == "intacto"); si(Disco.info(c.u("victima.txt"))?.st_nlink == 1)
    }
    Banco.prueba("un único elemento oculto no se cuela suelto en la carpeta") { c in
        c.archivo("o/.zshenv", "x"); si(Banco.orden("/usr/bin/zip", ["-q", "../regalo.zip", ".zshenv"], en: c.u("o")).0 == 0)
        let x = c.motor.descomprimir(c.u("regalo.zip")); si(!c.hay(".zshenv")); si(c.lee("regalo/.zshenv") == "x", "\(x)")
    }
    Banco.prueba("dañado, vacío y con contraseña: error claro y sin restos") { c in
        c.archivo("roto.zip", "esto no es un zip"); c.archivo("s", "secreto")
        si(Banco.orden("/usr/bin/zip", ["-q", "-P", "clave", "c.zip", "s"], en: c.dir).0 == 0)
        let h = c.nombres("")
        for n in ["roto.zip", "c.zip"] { si(c.motor.descomprimir(c.u(n)).fallos.count == 1, n) }
        si(c.nombres("") == h, "\(c.nombres(""))")
    }
    Banco.prueba("lo extraído conserva la marca de descarga de macOS") { c in
        c.archivo("a/x"); _ = c.motor.comprimir([c.u("a")], en: c.dir); let q = Array("0083;0;Prueba;".utf8); setxattr(c.u("a.zip").path, "com.apple.quarantine", q, q.count, 0, 0)
        _ = c.motor.descomprimir(c.u("a.zip")); si(getxattr(c.u("a 2/x").path, "com.apple.quarantine", nil, 0, 0, 0) > 0)
    }
}

func pruebasVarias() {
    print("Listado, búsqueda y vigilancia")
    Banco.prueba("ordenar y filtrar") { c in
        for n in ["archivo 10", "archivo 2", "Árbol", "zeta"] { c.archivo(n) }; c.carpeta("zz"); c.archivo(".oculto")
        // Carpeta a la que se llega por un atajo del sistema (/var → /private/var): las rutas siguen bajo la pedida.
        let tmp = URL(fileURLWithPath: "/var/tmp/MiArchivos-prueba-\(getpid())"); try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        try Data().write(to: tmp.hijo("ñ é.txt")); si(try Listado.leer(tmp, ocultos: false).map(\.url.path) == [tmp.path + "/ñ é.txt"]); try FileManager.default.removeItem(at: tmp)
        let l = try Listado.leer(c.dir, ocultos: false); si(!l.contains { $0.nombre == ".oculto" })
        si(Listado.ordenar(l, por: .nombre, ascendente: true, carpetasPrimero: true).map(\.nombre) == ["zz", "Árbol", "archivo 2", "archivo 10", "zeta"])
        si(Listado.filtrar(l, "ARBOL").count == 1); si(Listado.filtrar(l, "10 arch").count == 1); si(try Listado.leer(c.dir, ocultos: true).contains { $0.nombre == ".oculto" })
    }
    Banco.prueba("los cambios de la carpeta llegan solos; los de dentro no") { c in
        c.carpeta("v/sub"); let v = Vigilante(); var n = 0; v.alCambiar = { _ in n += 1 }; v.vigilar([c.u("v")])
        func esperar(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        esperar(1); n = 0; c.archivo("v/nuevo"); esperar(1.2); si(n > 0, "no avisó")
        let antes = n; try Data().write(to: c.u("v/sub/x")); esperar(1.2); si(n == antes, "avisó de una subcarpeta"); v.parar()
    }
}

func pruebasDiscos() {
    print("Entre discos (imágenes de disco de 16 MB creadas para la prueba)")
    for (fs, n) in [("APFS", "APFS"), ("ExFAT", "exFAT")] {
        let img = Banco.raiz.appendingPathComponent("disco-\(n).dmg"), punto = URL(fileURLWithPath: Vigilante.real(NSTemporaryDirectory())).appendingPathComponent("MiArchivos-prueba-\(getpid())-\(n)")
        try! FileManager.default.createDirectory(at: punto, withIntermediateDirectories: true)
        let c1 = Banco.orden("/usr/bin/hdiutil", ["create", "-size", "16m", "-fs", fs, "-volname", "Prueba\(n)", "-quiet", img.path])
        let c2 = Banco.orden("/usr/bin/hdiutil", ["attach", img.path, "-nobrowse", "-noautoopen", "-mountpoint", punto.path])
        guard c1.0 == 0, c2.0 == 0 else { Banco.titulo = "montar \(n)"; si(false, "\(c1) \(c2)"); continue }
        defer { let d = Banco.orden("/usr/bin/hdiutil", ["detach", punto.path, "-force", "-quiet"]); if d.0 != 0 { print("     no se pudo desmontar: \(d.1)") }; rmdir(punto.path) }
        Banco.montajes = [punto]
        func vacio(_ s: String) { let v = Set((try? Disco.hijos(punto)) ?? []).filter { !$0.hasPrefix(".") }; si(v.isEmpty, "\(s): \(v)") }
        func limpia() { for h in (try? Disco.hijos(punto)) ?? [] where !h.hasPrefix(".") || h == ".papelera" { try? FileManager.default.removeItem(at: punto.appendingPathComponent(h)) } }
        Banco.prueba("\(n): mover comprueba la copia, retira el original y se deshace") { c in
            c.archivo("a/ñ 🎉.txt", "é"); c.grande("a/g", 2); if fs == "APFS" { symlink("ñ 🎉.txt", c.u("a/l").path) }
            let p = fs == "APFS", h = c.huella(c.u("a"), permisos: p)
            let r = c.motor.mover([c.u("a")], a: punto, resolver: c.nunca); si(r.fallos.isEmpty, "\(r.fallos)"); si(!c.hay("a")); si(c.huella(punto.appendingPathComponent("a"), permisos: p) == h)
            let v = c.motor.deshacer(r.pasos); si(v.fallos.isEmpty, "\(v.fallos)"); si(c.huella(c.u("a"), permisos: p) == h); si(!Disco.existe(punto.appendingPathComponent("a"))); limpia()
        }
        Banco.prueba("\(n): si el original cambia durante el traslado, se queda") { c in
            let o = c.archivo("a.txt", "uno")
            c.motor.ganchos.antesDeColocar = { _ in try! Data("dos, más nuevo".utf8).write(to: o) }
            let r = c.motor.mover([o], a: punto, resolver: c.nunca); c.motor.ganchos.antesDeColocar = nil
            si(c.lee("a.txt") == "dos, más nuevo", "\(r)"); si(r.fallos.count == 1); limpia()
        }
        Banco.prueba("\(n): copia dañada: no se mueve y el original sigue") { c in
            c.archivo("a/x", "correcto"); let h = c.huella(c.u("a"))
            c.motor.ganchos.trasCopiar = { t in try! Data("corrupto".utf8).write(to: t.appendingPathComponent("x")) }
            let r = c.motor.mover([c.u("a")], a: punto, resolver: c.nunca); si(r.fallos.count == 1 && r.pasos.isEmpty); si(c.huella(c.u("a")) == h); vacio("resto")
        }
        Banco.prueba("\(n): sin espacio, avisando antes y llenándose a mitad") { c in
            c.grande("a/g", 24); c.archivo("a/x"); let h = c.huella(c.u("a"))
            for sin in [false, true] {
                c.motor.ganchos.sinComprobarEspacio = sin
                for r in [c.motor.copiar([c.u("a")], a: punto, resolver: c.nunca), c.motor.mover([c.u("a")], a: punto, resolver: c.nunca)] { si(r.fallos.first?.error.codigo == ENOSPC, "\(r.fallos)"); si(r.pasos.isEmpty) }
                si(c.huella(c.u("a")) == h); vacio("resto con sinComprobar=\(sin)")
            }
        }
        Banco.prueba("\(n): si el original no se puede retirar, quedan los dos y se avisa") { c in
            c.archivo("a"); c.papelera.falla = true; let r = c.motor.mover([c.u("a")], a: punto, resolver: c.nunca)
            si(r.fallos.count == 1 && r.pasos.count == 1); si(c.lee("a") == "hola"); si(Disco.existe(punto.appendingPathComponent("a"))); limpia()
        }
        Banco.prueba("\(n): cancelar mientras se comprueba") { c in
            c.grande("a", 6); let t = Trabajo(); c.motor.ganchos.trasCopiar = { _ in t.cancelar() }
            let r = c.motor.mover([c.u("a")], a: punto, trabajo: t, resolver: c.nunca); si(r.cancelado); si(c.hay("a")); vacio("resto")
        }
        Banco.prueba("\(n): conservar ambos, reemplazar y renombrar") { c in
            c.archivo("a", "nuevo"); let d = punto.appendingPathComponent("a"); try Data("viejo".utf8).write(to: d)
            si(c.motor.copiar([c.u("a")], a: punto, resolver: c.responde(.conservarAmbos)).fallos.isEmpty); si(Disco.existe(punto.appendingPathComponent("a 2")))
            let r = c.motor.copiar([c.u("a")], a: punto, resolver: c.responde(.reemplazar)); si(r.fallos.isEmpty, "\(r.fallos)"); si((try? String(contentsOf: d, encoding: .utf8)) == "nuevo")
            si(c.motor.deshacer(r.pasos).fallos.isEmpty); si((try? String(contentsOf: d, encoding: .utf8)) == "viejo")
            si(c.motor.renombrar(d, a: "a 2").fallos.count == 1, "no pisa"); si(c.motor.renombrar(d, a: "A").fallos.isEmpty); limpia()
        }
    }
}
