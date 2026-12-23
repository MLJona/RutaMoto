// swift-tools-version:5.9
// SPDX-License-Identifier: AGPL-3.0-or-later
// Banco de pruebas en macOS (sin Xcode): compila las pantallas de App/ y las conecta al tablero simulado.
import PackageDescription

let package = Package(
    name: "Pruebas",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../Packages/OpenCfMotoKit")],
    targets: [
        .executableTarget(name: "PruebaMac", dependencies: [
            .product(name: "OpenCfMotoCore", package: "OpenCfMotoKit"),
            .product(name: "OpenCfMotoApple", package: "OpenCfMotoKit"),
            .product(name: "OpenCfMotoAppModel", package: "OpenCfMotoKit"),
        ]),
    ]
)
