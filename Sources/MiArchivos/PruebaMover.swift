import AppKit
import Nucleo
import QuartzCore

/// Mide qué pasa al llevar una ventana de una pantalla a otra. Solo mueve ventanas de esta ejecución y no lee la pantalla.
enum PruebaMover {
    private static var registro: FileHandle!
    private static func di(_ s: String) { registro.write(Data((s + "\n").utf8)) }
    private static func f(_ d: Double, _ n: Int = 1) -> String { String(format: "%.\(n)f", d) }
    private static func esperar(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    /// Posición de la ventana según el servidor de ventanas, que es lo que se ve.
    static func enServidor(_ n: Int) -> CGRect? {
        guard let l = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(n)) as? [[String: Any]], let b = l.first?[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: b)
    }

    static func empezar(_ v: Ventana, _ salida: String) {
        FileManager.default.createFile(atPath: salida, contents: nil, attributes: [.posixPermissions: 0o600]); registro = FileHandle(forWritingAtPath: salida)
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { _ in
            for s in NSScreen.screens { di("pantalla \(s.frame) x\(s.backingScaleFactor) \(s.maximumFramesPerSecond) Hz") }
            guard NSScreen.screens.count > 1 else { di("SOLO UNA PANTALLA"); di("FIN"); exit(0) }
            if CommandLine.arguments.contains("--a-mano") { aMano(v); return }
            if CommandLine.arguments.contains("--cruce") { cruce(v); di("FIN"); exit(0) }
            if CommandLine.arguments.contains("--agarre") { agarre(v); di("FIN"); exit(0) }
            let solo = CommandLine.arguments.contains("--solo-vitral")
            if !solo {
                v.window?.orderOut(nil)
                for (n, k) in [("estándar", 0), ("transparente", 1), ("cristal", 2), ("cristal sin sombra", 3)] { let w = simple(k); w.makeKeyAndOrderFront(nil); esperar(0.4); medir(n, w); w.close() }
                v.window?.makeKeyAndOrderFront(nil)
            }
            v.activo.ir(Entorno.raiz!.appendingPathComponent("Fotos")); esperar(1.5)
            if CommandLine.arguments.contains("--repetir") { for _ in 0..<8 { medir("Vitral", v.window!) }; di("FIN"); exit(0) }
            for m in ModoVista.allCases { v.activo.cambiarModo(m); esperar(0.6); let r = v.recolocados; medir("Vitral, \(m.rawValue)", v.window!); di("     botones recolocados: \(v.recolocados - r)") }
            Ajustes.yo.info = true; v.activo.cambiarModo(.iconos); esperar(0.3); v.activo.vista.seleccionar([Entorno.raiz!.appendingPathComponent("Fotos/Lago.png").path], revelar: true); v.activo.seleccionCambio(); esperar(1.2)
            medir("Vitral, con vista previa (visible \(v.previaVisible))", v.window!)
            if v.paneles.count < 2 { v.alternarDoble(nil); esperar(1) }
            medir("Vitral, dos paneles", v.window!)
            di("FIN"); exit(0)
        }
    }
    private static func simple(_ k: Int) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 740), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.title = "Prueba"
        if k > 0 { w.isOpaque = false; w.backgroundColor = .clear; w.styleMask.insert(.fullSizeContentView); w.titlebarAppearsTransparent = true }
        if k > 1 { Fondo(frame: w.contentView!.bounds).llenar(w.contentView!) }
        if k > 2 { w.hasShadow = false }
        return w
    }

    /// Segunda ronda: una pieza distinta en cada ventana.
    private static func pieza(_ k: Int) -> NSWindow {
        let w = VentanaBase(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 740), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.title = "Prueba"
        if k != 1 { w.styleMask.insert(.fullSizeContentView); w.titlebarAppearsTransparent = true }
        if k > 0 { w.isOpaque = false; w.backgroundColor = .clear; Fondo(frame: w.contentView!.bounds).llenar(w.contentView!) }
        if k == 2 { w.toolbar = NSToolbar(identifier: "prueba"); w.toolbarStyle = .unified; w.titleVisibility = .hidden }
        return w
    }

    // MARK: Arrastre de verdad
    /// Enseña cuatro ventanas, una tras otra, para que la persona arrastre cada una. Solo apunta tiempos, la posición de esa ventana y la
    /// del ratón mientras la arrastra: no lee la pantalla, ni teclas, ni otras ventanas.
    private static func aMano(_ v: Ventana) {
        v.activo.ir(Entorno.raiz!.appendingPathComponent("Fotos"))
        let otra = Ventana(guardada: v.guardable); otra.window!.isOpaque = true; otra.window!.backgroundColor = .windowBackgroundColor
        var l: [(String, NSWindow)] = [("estándar", simple(0)), ("cristal", simple(2)), ("Vitral", v.window!), ("Vitral opaca", otra.window!)]
        if CommandLine.arguments.contains("--ronda2") {
            (v.window as? VentanaBase)?.arrastrePropio = true
            l = [("solo barra transparente", pieza(0)), ("solo cristal", pieza(1)), ("cristal con barra de herramientas", pieza(2)), ("Vitral, arrastre propio", v.window!)]
        }
        l.forEach { $0.1.orderOut(nil) }
        l.forEach { $0.1.standardWindowButton(.closeButton)?.isEnabled = false }
        let limite = Date().addingTimeInterval(1800)
        func una(_ i: Int) {
            guard i < l.count else { di("FIN"); exit(0) }
            let (n, w) = l[i], s = NSScreen.screens[0].visibleFrame, a = Arrastre(w), m = Mando(i + 1, l.count)
            m.translatesAutoresizingMaskIntoConstraints = false; w.contentView!.addSubview(m)
            NSLayoutConstraint.activate([m.centerXAnchor.constraint(equalTo: w.contentView!.centerXAnchor), m.centerYAnchor.constraint(equalTo: w.contentView!.centerYAnchor)])
            w.setFrameOrigin(NSPoint(x: s.midX - w.frame.width / 2, y: s.midY - w.frame.height / 2)); w.makeKeyAndOrderFront(nil)
            // Solo la primera se pone delante; las demás salen porque la persona acaba de usar la anterior.
            if i == 0 { NSApp.activate() }
            var hecho = false
            func acabar(_ r: String, cerrar: Bool = false) {
                guard !hecho else { return }
                hecho = true
                di("\(i + 1) \(n): \(r.uppercased()) | " + a.acabar(puntos: "\(CommandLine.arguments[CommandLine.arguments.firstIndex(of: "--mover")! + 1]).\(i + 1).csv"))
                a.sucesos.prefix(60).forEach { di("     " + $0) }
                w.orderOut(nil)
                if cerrar { di("CERRADA"); di("FIN"); exit(0) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { una(i + 1) }
            }
            m.alElegir = { acabar($0, cerrar: $0 == "cerrar") }
            var suelta: Date?
            a.alCambiar = { m.cruces($0) }
            let r = Timer(timeInterval: 0.25, repeats: true) { r in
                if hecho { r.invalidate(); return }
                if Date() > limite { acabar("caducó", cerrar: true); return }
                // Tras los cuatro cruces se dan 20 segundos para contestar.
                if a.cruces >= 4, NSEvent.pressedMouseButtons & 1 == 0 { suelta = suelta ?? Date(); if Date().timeIntervalSince(suelta!) > 20 { acabar("sin respuesta") } } else { suelta = nil }
            }
            RunLoop.main.add(r, forMode: .common)
            a.empezar()
            // Para probar el recorrido sin nadie delante.
            if CommandLine.arguments.contains("--simulado") {
                for k in 1...4 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * 0.5) { w.setFrameOrigin(k % 2 == 1 ? NSPoint(x: NSScreen.screens[1].frame.minX + 200, y: 0) : NSPoint(x: 100, y: 50)) } }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { m.botones[i % 3].performClick(nil) }
            }
        }
        una(0)
    }
    /// Número, instrucción y botones de respuesta.
    private final class Mando: NSView {
        var alElegir: ((String) -> Void)?, botones: [NSButton] = []
        private let cuenta = NSTextField(labelWithString: "Cruces: 0 de 4")
        init(_ i: Int, _ n: Int) {
            super.init(frame: .zero)
            wantsLayer = true; layer?.backgroundColor = NSColor.systemIndigo.cgColor; layer?.cornerRadius = 22
            func t(_ s: String, _ f: CGFloat) -> NSTextField { let x = NSTextField(labelWithString: s); x.font = .systemFont(ofSize: f, weight: .bold); x.textColor = .white; x.alignment = .center; return x }
            cuenta.textColor = .white; cuenta.font = .systemFont(ofSize: 16, weight: .medium)
            for (k, s) in ["Va bien", "Da tirones", "Siguiente", "Cerrar prueba"].enumerated() { let b = NSButton(title: s, target: self, action: #selector(pulsar)); b.tag = k; b.controlSize = .large; b.bezelStyle = .rounded; b.refusesFirstResponder = true; botones.append(b) }
            let f1 = NSStackView(views: [botones[0], botones[1]]), f2 = NSStackView(views: [botones[2], botones[3]]); f1.spacing = 16; f2.spacing = 16
            let c = NSStackView(views: [t("\(i)", 96), t("Arrástrame por arriba a la otra pantalla y vuelve, dos veces", 22), cuenta, f1, f2]); c.orientation = .vertical; c.spacing = 14
            c.edgeInsets = NSEdgeInsets(top: 20, left: 36, bottom: 26, right: 36); c.translatesAutoresizingMaskIntoConstraints = false; addSubview(c)
            NSLayoutConstraint.activate([c.leadingAnchor.constraint(equalTo: leadingAnchor), c.trailingAnchor.constraint(equalTo: trailingAnchor), c.topAnchor.constraint(equalTo: topAnchor), c.bottomAnchor.constraint(equalTo: bottomAnchor)])
        }
        required init?(coder: NSCoder) { fatalError() }
        func cruces(_ n: Int) { cuenta.stringValue = n < 4 ? "Cruces: \(n) de 4" : "¿Cómo ha ido? Pulsa «Va bien» o «Da tirones»" }
        @objc private func pulsar(_ b: NSButton) { alElegir?(["va bien", "da tirones", "siguiente", "cerrar"][b.tag]) }
    }
    /// Vigila una ventana mientras se arrastra.
    final class Arrastre: NSObject {
        struct Punto { let t: Double, raton: NSPoint, marco: CGRect, pulsado: Bool }
        let w: NSWindow; var alCambiar: ((Int) -> Void)?
        private(set) var cruces = 0, sucesos: [String] = []; private var puntos: [Punto] = [], escalas = 0, tamanos = 0, bloqueos: [Double] = [], despierto = 0.0, vuelta: CFRunLoopObserver?, obs: [NSObjectProtocol] = []
        private let c = NSLock(); private var parar = false
        init(_ w: NSWindow) { self.w = w }
        func empezar() {
            let n = w.windowNumber
            // Avisos con la misma hora que los puntos grabados, para ver qué pasa justo en el salto.
            func anota(_ s: String) { if NSEvent.pressedMouseButtons & 1 != 0 { sucesos.append(String(format: "%.4f ", CACurrentMediaTime()) + s) } }
            (w as? VentanaBase)?.alMarcar = { anota($0) }
            obs = [NotificationCenter.default.addObserver(forName: NSWindow.didChangeScreenNotification, object: w, queue: nil) { [unowned self] _ in cruces += 1; alCambiar?(cruces); anota("pantalla, marco \(Int(w.frame.minX)),\(Int(w.frame.minY))") },
                   NotificationCenter.default.addObserver(forName: NSWindow.didChangeBackingPropertiesNotification, object: w, queue: nil) { [unowned self] _ in escalas += 1; anota("escala, marco \(Int(w.frame.minX)),\(Int(w.frame.minY))") },
                   NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: w, queue: nil) { [unowned self] _ in tamanos += 1 }]
            vuelta = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue, true, Int.max) { [unowned self] _, a in
                let t = CACurrentMediaTime()
                if a == .afterWaiting { despierto = t } else if despierto > 0, NSEvent.pressedMouseButtons & 1 != 0 { bloqueos.append((t - despierto) * 1000) }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), vuelta, .commonModes)
            Thread.detachNewThread { [self] in
                while !(c.withLock { parar }) {
                    let q = CGEvent(source: nil)?.location ?? .zero, m = CGEventSource.buttonState(.combinedSessionState, button: .left)
                    if m, let f = PruebaMover.enServidor(n) { let p = Punto(t: CACurrentMediaTime(), raton: q, marco: f, pulsado: m); c.withLock { puntos.append(p) } }
                    usleep(3000)
                }
            }
        }
        func acabar(puntos ruta: String) -> String {
            c.withLock { parar = true }; obs.forEach(NotificationCenter.default.removeObserver); CFRunLoopRemoveObserver(CFRunLoopGetMain(), vuelta, .commonModes)
            let p = c.withLock { puntos }
            let t = "t,raton_x,raton_y,ventana_x,ventana_y,ancho,alto\n" + p.map { "\(String(format: "%.4f", $0.t)),\($0.raton.x),\($0.raton.y),\($0.marco.minX),\($0.marco.minY),\($0.marco.width),\($0.marco.height)" }.joined(separator: "\n")
            FileManager.default.createFile(atPath: ruta, contents: Data(t.utf8), attributes: [.posixPermissions: 0o600])
            return PruebaMover.resumir(p, cruces, escalas, tamanos, bloqueos)
        }
    }
    /// Al arrastrar, la distancia entre el ratón y la esquina de la ventana debe ser constante: cuando cambia, la ventana va por detrás o salta.
    static func resumir(_ p: [Arrastre.Punto], _ cruces: Int, _ escalas: Int, _ tamanos: Int, _ bloqueos: [Double]) -> String {
        var tramos: [[Arrastre.Punto]] = []
        for x in p { if let u = tramos.last?.last, x.t - u.t < 0.15 { tramos[tramos.count - 1].append(x) } else { tramos.append([x]) } }
        var desvios: [Double] = [], saltos: [String] = [], quieta: [Double] = [], n = 0
        for t in tramos {
            // Solo cuenta si esa pulsación movió la ventana.
            guard let a = t.first, t.contains(where: { hypot($0.marco.minX - a.marco.minX, $0.marco.minY - a.marco.minY) > 20 }) else { continue }
            n += 1
            let ox = a.raton.x - a.marco.minX, oy = a.raton.y - a.marco.minY
            var parada = a.t
            for (x, y) in zip(t, t.dropFirst()) {
                desvios.append(hypot(y.raton.x - y.marco.minX - ox, y.raton.y - y.marco.minY - oy))
                let dm = NSPoint(x: y.raton.x - x.raton.x, y: y.raton.y - x.raton.y), dv = NSPoint(x: y.marco.minX - x.marco.minX, y: y.marco.minY - x.marco.minY)
                if hypot(dv.x, dv.y) > 60, hypot(dv.x, dv.y) > 3 * hypot(dm.x, dm.y) + 20 { saltos.append("\(Int(dv.x)),\(Int(dv.y)) en x=\(Int(x.marco.minX))") }
                if dv != .zero || hypot(y.raton.x - x.raton.x, y.raton.y - x.raton.y) == 0 { if y.t - parada > 0.03 { quieta.append((y.t - parada) * 1000) }; parada = y.t }
            }
        }
        let d = desvios.sorted(), b = bloqueos.sorted(by: >).prefix(5)
        func q(_ k: Double) -> String { d.isEmpty ? "-" : f(d[Int(Double(d.count - 1) * k)], 0) }
        return "arrastres \(n), cruces \(cruces), muestras \(d.count); separación del ratón: mediana \(q(0.5)) p95 \(q(0.95)) p99 \(q(0.99)) peor \(q(1)) pt; saltos \(saltos.count) \(saltos.prefix(8)); parada con el ratón en marcha: \(quieta.count) veces, peor \(f(quieta.max() ?? 0, 0)) ms; hilo ocupado \(b.map { f($0, 0) }) ms; cambios de escala \(escalas), de tamaño \(tamanos)"
    }

    /// Segundos de procesador que lleva gastados el servidor de ventanas, que es quien compone el cristal y la sombra.
    private static func servidorCPU() -> Double {
        let p = Process(), t = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/ps"); p.arguments = ["-axo", "time=,comm="]; p.standardOutput = t
        try? p.run(); let s = String(decoding: t.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
        guard let l = s.split(separator: "\n").first(where: { $0.hasSuffix("/WindowServer") }), let x = l.split(separator: " ").first else { return 0 }
        return x.split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) }
    }

    /// ¿Quién mueve la ventana al agarrarla? Se le mandan, solo a ella, pulsar, arrastrar 80 puntos y soltar. Si la mueve el servidor de
    /// ventanas, que sigue al ratón de verdad, no se desplaza; si la mueve la app, se desplaza lo pedido.
    private static func agarre(_ v: Ventana) {
        let e = simple(0), c = simple(2); e.makeKeyAndOrderFront(nil); c.makeKeyAndOrderFront(nil); esperar(0.5)
        for (n, w) in [("estándar", e), ("cristal", c), ("Vitral", v.window!)] {
            w.setFrameOrigin(NSPoint(x: 120, y: 90)); w.makeKeyAndOrderFront(nil); esperar(0.5)
            for (x, y) in [(110, 8), (300, 14), (330, 27), (620, 27), (620, 45), (700, 4), (700, 52), (150, 70), (700, 300)] as [(CGFloat, CGFloat)] {
                let p = NSPoint(x: x, y: w.frame.height - y), antes = w.frame.origin, q = w.contentView!.superview!.hitTest(p)
                func ev(_ t: NSEvent.EventType, _ d: CGFloat) -> NSEvent { NSEvent.mouseEvent(with: t, location: NSPoint(x: p.x + d, y: p.y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseUp ? 0 : 1)! }
                NSApp.discardEvents(matching: .any, before: nil)
                if let b = w as? VentanaBase { b.raton = { b.convertPoint(toScreen: p) }; b.alMarcar = { if $0 == "performDrag" { di("     desde: " + Thread.callStackSymbols[3...9].map { $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst(3).joined(separator: " ").prefix(70) }.joined(separator: " < ")) } } }
                for i in 1...8 { NSApp.postEvent(ev(.leftMouseDragged, CGFloat(i * 10)), atStart: false) }
                NSApp.postEvent(ev(.leftMouseUp, 80), atStart: false)
                let t = CACurrentMediaTime(); (w as? VentanaBase)?.arrastres = 0
                w.sendEvent(ev(.leftMouseDown, 0)); let ms = (CACurrentMediaTime() - t) * 1000; esperar(0.25)
                di("\(n) (\(Int(x)), \(Int(y)) desde arriba): toca \(q.map { String(describing: type(of: $0)) } ?? "nada"), mueve \(Int(w.frame.minX - antes.x)), pulsar tarda \(f(ms)) ms, performDrag \((w as? VentanaBase)?.arrastres ?? -1)")
                w.setFrameOrigin(antes)
            }
        }
    }

    /// Arrastre completo con un ratón simulado dentro de la app: pulsa en la barra, cruza y suelta. En cada paso la ventana debe estar donde la lleva el ratón.
    private static func cruce(_ v: Ventana) {
        func si(_ n: String, _ b: Bool, _ d: String = "") { di((b ? "  OK    " : "  FALLO ") + n + (d.isEmpty ? "" : " — " + d)) }
        let w = v.window as! VentanaBase, a = NSScreen.screens[0].visibleFrame, b = NSScreen.screens[1].visibleFrame
        si("con dos pantallas la lleva Vitral", w.arrastrePropio == nil && NSScreen.screens.count > 1)
        func evento(_ t: NSEvent.EventType, _ p: NSPoint, _ c: Int = 1) -> NSEvent { NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: c, pressure: t == .leftMouseUp ? 0 : 1)! }
        /// La mayor separación entre lo pedido y el marco. El servidor presenta por fotogramas: solo puede enseñar posiciones ya pedidas, en orden y con poco retraso.
        func arrastra(_ d: NSPoint, _ h: NSPoint, _ n: Int) -> (app: Double, ajenas: Int, atras: Int, retraso: Double, ms: Double) {
            w.setFrameOrigin(d); esperar(0.3)
            let g = NSPoint(x: 330, y: w.frame.height - 14), tam = w.frame.size; var i = 0, peor = 0.0, pedidas: [(CGFloat, Double)] = [(d.x, CACurrentMediaTime())], ultima = 0, ajenas = 0, atras = 0, retraso = 0.0, lento = 0.0, antes: NSPoint?, t = CACurrentMediaTime()
            w.raton = {
                if let o = antes {
                    peor = max(peor, hypot(w.frame.minX - o.x, w.frame.minY - o.y), abs(w.frame.width - tam.width) + abs(w.frame.height - tam.height))
                    if let s = enServidor(w.windowNumber) {
                        if let k = pedidas.lastIndex(where: { abs($0.0 - s.minX) <= 1 }) {
                            if k < ultima { atras += 1 }; ultima = max(ultima, k)
                            if k + 1 < pedidas.count { retraso = max(retraso, (CACurrentMediaTime() - pedidas[k + 1].1) * 1000) }
                        } else { ajenas += 1 }
                    }
                }
                RunLoop.current.run(mode: .eventTracking, before: Date(timeIntervalSinceNow: 0.004)); lento = max(lento, (CACurrentMediaTime() - t) * 1000); t = CACurrentMediaTime()
                i += 1; let k = CGFloat(min(i, n)) / CGFloat(n), o = NSPoint(x: (d.x + (h.x - d.x) * k).rounded(), y: (d.y + (h.y - d.y) * k).rounded()); antes = o; if pedidas.last!.0 != o.x { pedidas.append((o.x, CACurrentMediaTime())) }
                return NSPoint(x: o.x + g.x, y: o.y + g.y)
            }
            NSApp.discardEvents(matching: .any, before: nil)   // clics de verdad que hubiera a medias
            for _ in 0..<n { NSApp.postEvent(evento(.leftMouseDragged, g), atStart: false) }
            NSApp.postEvent(evento(.leftMouseUp, g), atStart: false)
            w.sendEvent(evento(.leftMouseDown, g)); esperar(0.3)
            peor = max(peor, hypot(w.frame.minX - h.x, w.frame.minY - h.y)); w.raton = { NSEvent.mouseLocation }
            return (peor, ajenas, atras, retraso, lento)
        }
        let p = NSPoint(x: a.minX + 60, y: a.minY + 40), q = NSPoint(x: b.maxX - w.frame.width - 60, y: b.minY + 60), medio = NSPoint(x: a.maxX - w.frame.width / 2, y: a.minY + 50)
        func ida(_ n: String) {
            let r = v.recolocados
            for (s, d, h, k) in [("→ despacio", p, q, 160), ("← despacio", q, p, 160), ("→ rápido", p, q, 12), ("← rápido", q, p, 12), ("a caballo", p, medio, 60)] {
                let x = arrastra(d, h, k); si("\(n) \(s): sigue al ratón", x.app <= 1 && x.ajenas == 0 && x.atras == 0 && x.retraso < 100, "separación \(f(x.app)) pt; en pantalla: posiciones no pedidas \(x.ajenas), hacia atrás \(x.atras), retraso \(f(x.retraso, 0)) ms; paso más lento \(f(x.ms)) ms")
            }
            let bs = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { w.standardWindowButton($0) }.map { $0.convert($0.bounds, to: nil) }
            si("\(n): botones alineados", bs.count == 3 && bs.allSatisfy { abs($0.midY - (w.frame.height - Ventana.centroBarra)) < 1 } && abs(bs[0].minX - Ventana.margenBotones) < 1.5, "\(bs.map { "\(f($0.minX)),\(f(w.frame.height - $0.midY))" }) recolocados \(v.recolocados - r)")
        }
        v.activo.ir(Entorno.raiz!.appendingPathComponent("Fotos")); esperar(1)
        for m in ModoVista.allCases { v.activo.cambiarModo(m); esperar(0.4); ida(m.rawValue) }
        v.activo.cambiarModo(.iconos); Ajustes.yo.info = true; esperar(0.3)
        let fm = FileManager.default, todo = (fm.enumerator(at: Entorno.raiz!, includingPropertiesForKeys: nil)?.allObjects as? [URL]) ?? []
        for (n, ext) in [("con foto", ["png", "jpg", "jpeg"]), ("con vídeo", ["mov", "mp4", "m4v"])] {
            guard let u = todo.first(where: { ext.contains($0.pathExtension.lowercased()) }) else { di("  --    \(n): no hay muestra"); continue }
            v.activo.ir(u.deletingLastPathComponent()); esperar(1); v.activo.vista.seleccionar([u.path], revelar: true); v.activo.seleccionCambio(); esperar(1.2)
            ida("vista previa \(n) (visible \(v.previaVisible))")
        }
        if v.paneles.count < 2 { v.alternarDoble(nil); esperar(0.8) }
        ida("dos paneles")
        // Arriba del todo, la barra de título no se mete bajo la barra de menús.
        si("no se mete bajo la barra de menús", VentanaBase.origen(raton: NSPoint(x: a.midX, y: a.maxY + 5), agarre: NSPoint(x: 300, y: 700), alto: 740).y == a.maxY - 740)
        w.setFrameOrigin(p); NSApp.discardEvents(matching: .any, before: nil)
        let t0 = CACurrentMediaTime(); w.sendEvent(evento(.leftMouseDown, NSPoint(x: 330, y: w.frame.height - 14))); let tardo = CACurrentMediaTime() - t0
        si("acaba aunque falte el aviso de soltar", tardo < 1.5, "\(f(tardo * 1000, 0)) ms")
        // Un clic sin mover no la desplaza, y el doble clic hace lo mismo que con el arrastre de macOS.
        w.setFrameOrigin(p); esperar(0.2); let g = NSPoint(x: 330, y: w.frame.height - 14)
        w.raton = { w.convertPoint(toScreen: g) }
        NSApp.postEvent(evento(.leftMouseUp, g), atStart: false); w.sendEvent(evento(.leftMouseDown, g)); esperar(0.3)
        si("un clic no la mueve", w.frame.origin == p)
        var tras: [NSRect] = []
        for propio in [false, true] {
            w.arrastrePropio = propio; w.setFrame(NSRect(origin: p, size: NSSize(width: 1180, height: 740)), display: true); esperar(0.4)
            for c in 1...2 { let h = NSPoint(x: 330, y: w.frame.height - 14); NSApp.postEvent(evento(.leftMouseUp, h, c), atStart: false); w.sendEvent(evento(.leftMouseDown, h, c)); esperar(0.1) }
            esperar(0.8); tras.append(w.frame)
        }
        si("doble clic igual que en macOS", tras[0] == tras[1], "\(tras)")
        w.arrastrePropio = nil
    }

    /// Cruza de la primera pantalla a la segunda y vuelve, con un paso por fotograma.
    private static func medir(_ nombre: String, _ w: NSWindow) {
        let a = NSScreen.screens[0].visibleFrame, b = NSScreen.screens[1].visibleFrame
        let p = NSPoint(x: a.minX + 60, y: a.midY - w.frame.height / 2), q = NSPoint(x: b.maxX - w.frame.width - 60, y: b.midY - w.frame.height / 2)
        for (sentido, d, h) in [("→", p, q), ("←", q, p)] {
            w.setFrameOrigin(d); esperar(0.6)
            let c = servidorCPU(), t = Marcha(w, d, h); t.empezar(); while !t.fin { esperar(0.05) }
            di("\(nombre) \(sentido): " + t.resumen() + "; servidor de ventanas \(f((servidorCPU() - c) * 1000, 0)) ms de CPU"); esperar(0.2)
        }
    }

    final class Marcha: NSObject {
        let w: NSWindow, d: NSPoint, h: NSPoint, dura = 1.8
        var atras: [String] = [], cpuCruce = 0.0, enlace: CADisplayLink?, t0 = 0.0, ultimo = 0.0, fin = false
        var huecos: [Double] = [], esperados: [Double] = [], costes: [Double] = [], desvios = 0, tamanos = 0, saltos = 0, avisos: [String] = []
        private var obs: [NSObjectProtocol] = [], parar = false, servidor: [(Double, CGRect)] = [], vuelta: CFRunLoopObserver?, despierto = 0.0, bloqueos: [(Double, Double)] = []
        init(_ w: NSWindow, _ d: NSPoint, _ h: NSPoint) { self.w = w; self.d = d; self.h = h }
        func empezar() {
            t0 = CACurrentMediaTime(); ultimo = t0
            for (n, s) in [(NSWindow.didChangeScreenNotification, "pantalla"), (NSWindow.didChangeBackingPropertiesNotification, "escala"), (NSWindow.didResizeNotification, "tamaño")] {
                obs.append(NotificationCenter.default.addObserver(forName: n, object: w, queue: nil) { [unowned self] _ in self.avisos.append("\(s)@\(PruebaMover.f((CACurrentMediaTime() - self.t0) * 1000, 0))") })
            }
            // Tiempo que el hilo principal pasa ocupado en cada vuelta: mientras dura, la ventana no se redibuja.
            vuelta = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue, true, Int.max) { [unowned self] _, a in
                let t = CACurrentMediaTime()
                if a == .afterWaiting { self.despierto = t } else if self.despierto > 0 { self.bloqueos.append((self.despierto - self.t0, (t - self.despierto) * 1000)) }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), vuelta, .commonModes)
            let n = w.windowNumber
            Thread.detachNewThread { [self] in
                while !parar { if let r = PruebaMover.enServidor(n) { let t = CACurrentMediaTime(); DispatchQueue.main.async { self.servidor.append((t - self.t0, r)) } }; usleep(4000) }
            }
            enlace = w.displayLink(target: self, selector: #selector(paso)); enlace!.add(to: .main, forMode: .common)
        }
        @objc func paso(_ l: CADisplayLink) {
            let t = CACurrentMediaTime(), k = min(1, (t - t0) / dura)
            huecos.append((t - ultimo) * 1000); esperados.append(l.duration * 1000); ultimo = t
            let o = NSPoint(x: (d.x + (h.x - d.x) * k).rounded(), y: (d.y + (h.y - d.y) * k).rounded()), tam = w.frame.size
            w.setFrameOrigin(o)
            costes.append((CACurrentMediaTime() - t) * 1000)
            if abs(w.frame.minX - o.x) > 1 || abs(w.frame.minY - o.y) > 1 { desvios += 1 }
            if w.frame.size != tam { tamanos += 1 }
            if k >= 1 { l.invalidate(); parar = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.acabar() } }
        }
        private func acabar() {
            obs.forEach(NotificationCenter.default.removeObserver); CFRunLoopRemoveObserver(CFRunLoopGetMain(), vuelta, .commonModes)
            // La posición que se ve debe avanzar siempre en el mismo sentido.
            let s: CGFloat = h.x > d.x ? 1 : -1
            for (x, y) in zip(servidor, servidor.dropFirst()) where (y.1.minX - x.1.minX) * s < -1 { saltos += 1; if atras.count < 6 { atras.append("\(PruebaMover.f(x.0 * 1000, 0)):\(Int(x.1.minX))→\(Int(y.1.minX))") } }
            fin = true
        }
        func resumen() -> String {
            let tarde = zip(huecos, esperados).dropFirst(2).filter { $0 > $1 * 1.5 }.count, peor = bloqueos.sorted { $0.1 > $1.1 }.prefix(3)
            let c = costes.sorted()
            return "\(huecos.count) pasos, tarde \(tarde) (\(PruebaMover.f(Double(tarde) / Double(max(1, huecos.count)) * 100)) %), hueco peor \(PruebaMover.f(huecos.dropFirst(2).max() ?? 0)) ms; mover: mediana \(PruebaMover.f(c[c.count / 2], 2)) peor \(PruebaMover.f(c.last!)) ms; hilo ocupado: \(peor.map { "\(PruebaMover.f($0.1)) ms en \(PruebaMover.f($0.0 * 1000, 0))" }.joined(separator: ", ")); marco distinto del pedido \(desvios), cambios de tamaño \(tamanos), retrocesos vistos \(saltos) de \(servidor.count) \(atras.joined(separator: " ")); avisos \(avisos.joined(separator: " "))"
        }
    }
}
