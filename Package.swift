// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MiArchivos",
    platforms: [.macOS("26.0")],
    targets: [
        // Listado, operaciones de archivos, deshacer, renombrar en lote, comprimir y vigilancia. Sin interfaz.
        .target(name: "Nucleo", path: "Sources/Nucleo"),
        .executableTarget(name: "MiArchivos", dependencies: ["Nucleo"], path: "Sources/MiArchivos"),
        // Ejecutor de pruebas propio: las Command Line Tools no traen XCTest.
        .executableTarget(name: "Pruebas", dependencies: ["Nucleo"], path: "Sources/Pruebas"),
    ]
)
