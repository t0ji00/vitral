import Foundation
import Nucleo

let args = CommandLine.arguments
if args.count > 2, args[1] == "--generar" { Generar.hacer(URL(fileURLWithPath: args[2])); exit(0) }
if args.count > 2, args[1] == "--icono" { Icono.hacer(URL(fileURLWithPath: args[2])) }
// Pruebas CARPETA: todo ocurre dentro de esa carpeta.
guard args.count > 1 else { print("uso: Pruebas CARPETA"); exit(2) }
setvbuf(stdout, nil, _IOLBF, 0)
Banco.raiz = URL(fileURLWithPath: Vigilante.real(args[1])).appendingPathComponent("pruebas-\(getpid())")
try! FileManager.default.createDirectory(at: Banco.raiz, withIntermediateDirectories: true)
let inicio = Date()
// --nuevas: solo Papelera y desinstalar.
pruebasPapelera(); pruebasDesinstalar()
if !args.contains("--nuevas") { pruebasCopiar(); pruebasConflictos(); pruebasCancelar(); pruebasRenombrar(); pruebasDeshacer(); pruebasComprimir(); pruebasVarias() }
if !args.contains("--nuevas") { pruebasDiscos() }
Banco.limpiar(Banco.raiz)
print("\n\(Banco.bien) comprobaciones correctas, \(Banco.mal) fallos, \(String(format: "%.1f", Date().timeIntervalSince(inicio))) s")
exit(Banco.mal == 0 ? 0 : 1)
