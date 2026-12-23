// SPDX-License-Identifier: AGPL-3.0-or-later
// Recorre la app como lo haría el piloto, contra Herramientas/fakedash en 127.0.0.1:
// bienvenida → buscar → elegir ruta → ir → conectar → ver el tablero.
// Real: enlace, protocolo, RSA, vídeo H.264, dibujo, búsqueda y rutas por internet, y las pantallas.
// Simulado: el Wi-Fi de la moto, el GPS (sigue la ruta a 45 km/h) y la voz.
// Uso: PruebaMac <carpeta de salida> [segundos en vivo]

import AppKit
import SwiftUI
import OpenCfMotoCore
import OpenCfMotoApple
import OpenCfMotoAppModel

/// Sustituto del de iOS (App/Servicios/BatteryMonitor.swift usa UIKit).
final class BatteryMonitor: Sendable {
    static let shared = BatteryMonitor()
    var status: BatteryStatus? { nil }
}

/// Wi-Fi de la moto simulado: ya unido, con el tablero como puerta de enlace.
final class WifiSimulado: WifiJoining, @unchecked Sendable {
    let supportsAutomaticJoin = true
    private let red: WifiNetworkInfo
    init(ssid: String) {
        red = WifiNetworkInfo(isWifiAvailable: true, ssid: ssid, interfaceName: "lo0",
                              phoneIPv4: ConnectionTestingOverrides.loopbackPhoneIPv4, gateway: "127.0.0.1",
                              dashHostCandidates: ["127.0.0.1"], isLocalOnly: true, pathUnsatisfiedReason: "notAvailable")
    }
    func join(ssid: String, passphrase: String?) async throws -> WifiJoinResult { .alreadyJoined }
    func forget(ssid: String) {}
    func currentNetwork() async -> WifiNetworkInfo { red }
    func networkUpdates() -> AsyncStream<WifiNetworkInfo> { AsyncStream { $0.yield(self.red) } }
}

@MainActor
final class Prueba {
    let salida: URL
    let segundos: Double
    var fallos: [String] = []
    let reloj = SystemMonotonicClock()
    let gps = PreviewLocation()
    let proyeccion: ProjectionAdapter
    let modelo: AppModel
    /// QR de una 675 SR-R (modelid 37416 → perfil CFDL16).
    static let qr = "http://www.carbit.com.cn/downsdk/657/658/_sdk?modelid=37416&sn=PRUEBA&action=1&ssid=CFMOTO-PRUEBA&pwd=prueba-local&auth=wpa2-psk&name=675%20SR-R"

    init(salida: URL, segundos: Double) {
        self.salida = salida
        self.segundos = segundos
        let http = SmartHTTPClient(preferCellular: false)
        proyeccion = ProjectionAdapter(http: http, tileURLTemplate: BikeSettings().tileURLTemplate, clock: reloj)
        var s = AppServices.preview(flavor: .free, clock: reloj)
        s.location = gps
        s.projection = proyeccion
        s.http = http
        s.network = POSIXNetworkProvider()
        s.makeSigner = { try await SecKeyHuidSigner.generate() }
        s.wifi = WifiSimulado(ssid: "CFMOTO-PRUEBA")
        modelo = AppModel(services: s)
        modelo.connection.applyTestingOverrides(.loopback())
        modelo.ride.offersPocketMode = false
        proyeccion.instalarDiseno(en: modelo)
        var mapa = modelo.settings.current.map
        mapa.theme = .night
        modelo.settings.setMapPreferences(mapa)
    }

    func comprobar(_ bien: Bool, _ que: String) {
        print("\(bien ? "OK   " : "FALLO") \(que)")
        if !bien { fallos.append(que) }
    }

    func esperar(_ maximo: Double, _ condicion: () -> Bool) async -> Bool {
        let fin = reloj.now() + maximo
        while reloj.now() < fin {
            if condicion() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return condicion()
    }

    func capturar<V: View>(_ nombre: String, espera: Double = 1.2, _ vista: V) async {
        let raiz = NSHostingView(rootView: vista
            .environment(modelo)
            .environment(\.scenePhase, .active)  // fuera de una App real vale .background
            .environment(\.dibujanteTablero, proyeccion.renderer)
            .environment(\.relojTablero, { [reloj] in reloj.now() })
            .preferredColorScheme(.dark).tint(Theme.brand)
            .frame(width: 393, height: 800))
        let ventana = NSWindow(contentRect: NSRect(x: -3000, y: 0, width: 393, height: 800),
                               styleMask: [.borderless], backing: .buffered, defer: false)
        ventana.isReleasedWhenClosed = false
        ventana.appearance = NSAppearance(named: .darkAqua)
        ventana.contentView = raiz
        ventana.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(espera))
        if let mapa = raiz.bitmapImageRepForCachingDisplay(in: raiz.bounds) {
            raiz.cacheDisplay(in: raiz.bounds, to: mapa)
            try? mapa.representation(using: .png, properties: [:])?.write(to: salida.appendingPathComponent(nombre + ".png"))
        }
        ventana.contentView = nil
        ventana.close()
    }

    func correr() async {
        let nav = modelo.navigation
        modelo.start()
        await capturar("1-bienvenida", Raiz())
        modelo.permissions.completeOnboarding()

        // GPS quieto en el punto de partida (Bogotá).
        modelo.ride.startLocationPreview()
        let inicio = DemoRoutePlayer.defaultRoute[0]
        gps.emit(LocationFix(lat: inicio.lat, lon: inicio.lon, speedMps: 0, accuracyM: 5,
                             timeMs: Int64(Date().timeIntervalSince1970 * 1000)))
        await capturar("2-inicio-sin-moto", Raiz())
        await capturar("7a-tablero-sin-ruta", espera: 4, HojaTablero())
        await capturar("3-vincular", HojaVincular {})

        if case .paired = modelo.garage.pair(rawQR: Self.qr) { comprobar(true, "QR de 675 SR-R aceptado") }
        else { comprobar(false, "QR de 675 SR-R aceptado") }

        nav.query = "Monserrate"
        nav.searchNow()
        comprobar(await esperar(15) { !nav.results.isEmpty }, "búsqueda con resultados (\(nav.results.count))")
        await capturar("4-resultados", Raiz())
        let destino = Textos.ordenar(nav.results, para: nav.query).first ?? Place(name: "Plaza de Bolívar", lat: 4.59808, lon: -74.07604)
        nav.preview(destino)
        nav.clearSearch()
        let conRuta = await esperar(25) { nav.snapshot.preview?.selectedRoute != nil && nav.snapshot.preview?.loading == false }
        let ruta = nav.snapshot.preview?.selectedRoute
        comprobar(conRuta && ruta?.isStraightLine == false && (ruta?.steps.count ?? 0) > 1,
                  "ruta por calles con \(ruta?.steps.count ?? 0) maniobras y \(Int(ruta?.distanceM ?? 0)) m")
        await capturar("5-elegir-ruta", Raiz())
        await capturar("5a-tablero-elegir", espera: 3, HojaTablero())
        nav.go()
        comprobar(await esperar(5) { nav.snapshot.mode.isNavigating && nav.snapshot.route != nil }, "navegación iniciada")

        if let puntos = nav.snapshot.route?.points.map(\.point), puntos.count > 1 {
            DemoRoutePlayer(location: gps, route: puntos).startRetenido()
        }
        modelo.connection.connect()
        comprobar(await esperar(30) { modelo.connection.phase == .streaming }, "tablero en vivo")
        let desde = reloj.now()
        await capturar("6-navegando", espera: 4, Raiz())
        await capturar("7-tablero", espera: 3, HojaTablero())
        await capturar("8-ajustes", HojaMoto())
        await capturar("9-bolsillo", ModoBolsillo())
        await capturar("10-wifi-manual", HojaWifi(datos: ManualWifiJoinPrompt(ssid: "CFMOTO-PRUEBA", password: "prueba-local", message: "")))
        while reloj.now() - desde < segundos - 3 { try? await Task.sleep(for: .milliseconds(200)) }
        comprobar(modelo.connection.phase == .streaming, "sigue en vivo tras \(Int(reloj.now() - desde)) s")
        comprobar(nav.snapshot.cue != nil && nav.snapshot.route != nil, "indicación de giro activa: \(nav.snapshot.cue?.distanceText ?? "-") \(nav.snapshot.cue?.text ?? "-")")
        print("     perfil: \(modelo.connection.diagnostics.profileName ?? "-") · lienzo: \(modelo.ride.canvasSize)")
        // El tablero termina su sesión y cierra: la app debe notarlo y tratar de reconectar.
        comprobar(await esperar(15) { !modelo.connection.phase.isLive }, "detecta que el tablero se apagó (\(Textos.estado(modelo.connection)))")
        comprobar(await esperar(20) { modelo.connection.phase == .streaming }, "se reconecta sola")
        _ = await esperar(segundos + 5) { !modelo.connection.phase.isLive }  // hasta que el tablero cierre la segunda sesión
        modelo.connection.stop()
        comprobar(await esperar(5) { !modelo.connection.phase.showsStop }, "desconexión limpia")
        if let r = try? modelo.logs.exportLogs() {
            let copia = salida.appendingPathComponent("registro-app.txt")
            try? FileManager.default.removeItem(at: copia)
            try? FileManager.default.copyItem(at: r.url, to: copia)
        }
        print(fallos.isEmpty ? "APP: TODO BIEN" : "APP: \(fallos.count) FALLOS")
        exit(fallos.isEmpty ? 0 : 1)
    }
}

@MainActor private var recorridos: [DemoRoutePlayer] = []
extension DemoRoutePlayer {
    @MainActor func startRetenido() { recorridos.append(self); start() }
}

setvbuf(stdout, nil, _IOLBF, 0)
let argumentos = CommandLine.arguments
guard argumentos.count > 1 else { print("Uso: PruebaMac <carpeta de salida> [segundos]"); exit(2) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    if argumentos.count > 2, argumentos[2] == "diseno" { await revisarDiseno(URL(fileURLWithPath: argumentos[1])) }
    await Prueba(salida: URL(fileURLWithPath: argumentos[1]),
                 segundos: argumentos.count > 2 ? Double(argumentos[2]) ?? 25 : 25).correr()
}
app.run()
