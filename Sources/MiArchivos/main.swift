import AppKit
import Nucleo

// Opciones de desarrollo:
//   --pruebas CARPETA            trabaja solo dentro de CARPETA, con Papelera falsa y preferencias aparte
//   --captura MODO SALIDA.png    dibuja la ventana fuera de pantalla y la guarda (requiere --pruebas)
//   --autoprueba                 maneja la ventana fuera de pantalla con teclas, menús y arrastres simulados (requiere --pruebas)
//   --sistema REGISTRO [--disco MONTAJE]  prueba la Papelera real, Vista Rápida, enlaces y expulsar, con archivos propios (requiere --pruebas)
//   --botones REGISTRO           comprueba los botones de cerrar, minimizar y zoom en ventanas reales (requiere --pruebas)
//   --vista REGISTRO             prueba la barra espaciadora y el panel de vista previa en ventanas reales (requiere --pruebas)
//   --mover REGISTRO [--solo-vitral]  mide el paso de una pantalla a otra, junto a una ventana estándar (requiere --pruebas)
//   --predeterminada estado|si|no  consulta o cambia si las carpetas se abren con esta app (de verdad: no va con --pruebas)
//   --medir                      mide apertura, desplazamiento y reposo con la carpeta «Diez mil» (requiere --pruebas)
let args = CommandLine.arguments
if let i = args.firstIndex(of: "--pruebas"), args.count > i + 1 {
    let raiz = URL(fileURLWithPath: Vigilante.real(args[i + 1]))
    Entorno.raiz = raiz
    Ajustes.almacen = AlmacenEnMemoria()
}
if let i = args.firstIndex(of: "--predeterminada"), args.count > i + 1, !Entorno.pruebas { Predeterminada.orden(args[i + 1]) }
// «Mostrar en Finder» de esta app va siempre a Finder, aunque para las demás signifique Vitral. No se guarda en ningún sitio.
var propios = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
propios["NSFileViewer"] = Predeterminada.finder
UserDefaults.standard.setVolatileDomain(propios, forName: UserDefaults.argumentDomain)
let app = NSApplication.shared
if let i = args.firstIndex(of: "--captura"), args.count > i + 2, Entorno.pruebas {
    Entorno.captura = true
    app.setActivationPolicy(.prohibited)
    Captura.hacer(args[i + 1], URL(fileURLWithPath: args[i + 2]))
    exit(0)
}
if args.contains("--autoprueba"), Entorno.pruebas {
    Entorno.captura = true
    app.setActivationPolicy(.accessory)
    setvbuf(stdout, nil, _IOLBF, 0)
    exit(Autoprueba.hacer())
}
let delegado = App()
app.delegate = delegado
app.setActivationPolicy(.regular)
if args.contains("--medir"), Entorno.pruebas { delegado.alArrancar = { Medidor.empezar($0) } }
if let i = args.firstIndex(of: "--sistema"), args.count > i + 1, Entorno.pruebas { delegado.alArrancar = { PruebaSistema.empezar($0, delegado, args[i + 1]) } }
if let i = args.firstIndex(of: "--botones"), args.count > i + 1, Entorno.pruebas { delegado.alArrancar = { PruebaBotones.empezar($0, delegado, args[i + 1]) } }
if let i = args.firstIndex(of: "--mover"), args.count > i + 1, Entorno.pruebas { delegado.alArrancar = { PruebaMover.empezar($0, args[i + 1]) } }
if let i = args.firstIndex(of: "--vista"), args.count > i + 1, Entorno.pruebas {
    // Las muestras se crean antes de abrir la ventana, para no perder el foco esperando.
    if args.contains(where: ["--panel", "--consumo", "--disco"].contains) { PruebaVista.muestras() }
    delegado.alArrancar = { PruebaVista.empezar($0, delegado, args[i + 1]) }
}
app.run()
