import AppKit
import QuartzCore
import Nucleo

/// Mediciones de rendimiento sobre la ventana real.
enum Medidor {
    static func cpu() -> Double {
        var r = rusage(); getrusage(RUSAGE_SELF, &r)
        return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6
    }
    static func memoria() -> Double {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let k = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return k == KERN_SUCCESS ? Double(i.phys_footprint) / 1_048_576 : -1
    }
    static func di(_ s: String) { print(s); fflush(stdout) }
    static func f(_ d: Double, _ n: Int = 1) -> String { String(format: "%.\(n)f", d) }

    static func empezar(_ v: Ventana) {
        let u = Entorno.raiz!.appendingPathComponent("Diez mil"), p = v.activo!
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            di("memoria al arrancar: \(f(memoria())) MB")
            abrir(p, u, [.iconos, .lista], []) { reposo(v, "10.000 en lista") { desplazar(v) } }
        }
    }
    /// Abre la carpeta varias veces en cada vista y mide hasta que queda dibujada.
    private static func abrir(_ p: Panel, _ u: URL, _ modos: [ModoVista], _ t: [Double], _ fin: @escaping () -> Void) {
        guard let m = modos.first else { fin(); return }
        if t.isEmpty { p.ir(Entorno.raiz!); p.cambiarModo(m) }
        guard t.count < 5 else {
            let o = t.sorted()
            di("abrir 10.000 (\(m.rawValue)): primera \(f(t[0])) ms, mediana \(f(o[2])) ms, peor \(f(o[4])) ms · \(p.visibles.count) elementos · memoria \(f(memoria())) MB")
            abrir(p, u, Array(modos.dropFirst()), [], fin); return
        }
        p.ir(Entorno.raiz!)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let a = CACurrentMediaTime()
            p.alMostrar = {
                p.window?.contentView?.layoutSubtreeIfNeeded(); p.window?.displayIfNeeded(); CATransaction.flush()
                let ms = (CACurrentMediaTime() - a) * 1000
                DispatchQueue.main.async { abrir(p, u, modos, t + [ms], fin) }
            }
            p.ir(u)
        }
    }
    private static func reposo(_ v: Ventana, _ que: String, _ fin: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            let c = cpu(), t = CACurrentMediaTime()
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
                let d = CACurrentMediaTime() - t
                di("reposo (\(que)): \(f((cpu() - c) / d * 100, 3)) % de un núcleo durante \(f(d)) s · memoria \(f(memoria())) MB")
                fin()
            }
        }
    }
    /// Desplaza de arriba abajo a 60 pasos por segundo y mide lo que cuesta cada paso.
    private static func desplazar(_ v: Ventana) {
        func pasar(_ modos: [ModoVista]) {
            guard let m = modos.first else { reposo(v, "tras desplazar") { NSApp.terminate(nil) }; return }
            v.activo.cambiarModo(m)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                let doc = v.activo.vista.principal, s = doc.enclosingScrollView!
                var t: [Double] = [], y: CGFloat = 0
                Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { r in
                    let a = CACurrentMediaTime()
                    y += 90
                    s.contentView.scroll(to: NSPoint(x: 0, y: y)); s.reflectScrolledClipView(s.contentView)
                    v.window?.displayIfNeeded(); CATransaction.flush()
                    t.append((CACurrentMediaTime() - a) * 1000)
                    if t.count == 360 {
                        r.invalidate()
                        let o = t.sorted()
                        di("desplazar (\(m.rawValue)): mediana \(f(o[180])) ms, p95 \(f(o[342])) ms, peor \(f(o[359])) ms por paso; pasos de más de 16,7 ms: \(t.filter { $0 > 16.7 }.count) de 360")
                        pasar(Array(modos.dropFirst()))
                    }
                }
            }
        }
        pasar([.iconos, .lista])
    }
}
