// SPDX-License-Identifier: AGPL-3.0-or-later
// Arranque de la app. Une los adaptadores de iOS con los modelos del kit.
// Adaptado de AppPlatform.swift y OpenCfMotoApp.swift (OpenCfMoto para iOS).

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoApple
import OpenCfMotoAppModel

@main
struct RutaMotoApp: App {
    @Environment(\.scenePhase) private var fase

    init() { Plataforma.compartida.modelo.start() }

    var body: some Scene {
        WindowGroup {
            Raiz()
                .environment(Plataforma.compartida.modelo)
                .environment(\.dibujanteTablero, Plataforma.compartida.proyeccion.renderer)
                .environment(\.relojTablero, { Plataforma.compartida.reloj.now() })
                .preferredColorScheme(.dark)
                .tint(Theme.brand)
                .onOpenURL { Plataforma.compartida.modelo.handleOpenURL($0) }
        }
        .onChange(of: fase) { _, nueva in
            let estado: AppScenePhase = nueva == .active ? .active : nueva == .background ? .background : .inactive
            Plataforma.compartida.modelo.scenePhaseChanged(estado)
        }
    }
}

@MainActor
final class Plataforma {
    static let compartida = Plataforma()

    let modelo: AppModel
    let proyeccion: ProjectionAdapter
    let reloj: MonotonicClock
    /// GPS simulado (solo en el Simulador, donde no hay moto).
    private var recorrido: DemoRoutePlayer?

    private init() {
        // La app está solo en español, aunque el iPhone esté en otro idioma (voz, giros y tablero).
        if Locale.preferredLanguages.first?.hasPrefix("es") != true {
            UserDefaults.standard.set(["es-MX"], forKey: "AppleLanguages")
        }
        let reloj = SystemMonotonicClock()
        self.reloj = reloj
        let http = SmartHTTPClient(preferCellular: false)
        let proyeccion = ProjectionAdapter(http: http, tileURLTemplate: BikeSettings().tileURLTemplate, clock: reloj)
        self.proyeccion = proyeccion
        BatteryMonitor.shared.start()
        #if DEBUG
        Log.shared.echoToConsole = true
        #endif

        #if OCM_NO_HOTSPOT
        let variante = BuildFlavor.free
        #else
        let variante = BuildFlavor.full
        #endif

        #if targetEnvironment(simulator)
        var servicios = AppServices.preview(flavor: variante, clock: reloj)
        let gps = PreviewLocation()
        servicios.location = gps
        servicios.projection = proyeccion
        servicios.http = http
        modelo = AppModel(services: servicios)
        let recorrido = DemoRoutePlayer(location: gps, now: servicios.now)
        recorrido.start()
        self.recorrido = recorrido
        #else
        let guardado = UserDefaultsKeyValueStore.appGroup()
        modelo = AppModel(services: AppServices(
            keyValueStore: guardado,
            secretStore: KeychainSecretStore(thisDeviceOnly: true),
            http: http,
            setPreferCellular: { [http] si in http.preferCellular = si },
            network: POSIXNetworkProvider(),
            discovery: BonjourDashDiscovery(),
            makeSigner: {
                do { return try await SecKeyHuidSigner.generate() } catch { return PureSwiftHuidSigner.generate() }
            },
            wifi: WifiAdapter(flavor: variante),
            location: LocationAdapter(clock: reloj),
            speech: SpeechAdapter(),
            handlebar: HandlebarAdapter(clock: reloj),
            projection: proyeccion,
            mirror: MirrorAdapter(),
            system: IOSSystem(flavor: variante, store: guardado),
            files: Self.carpetas(),
            clock: reloj))
        #endif
        // El modo bolsillo se activa con su botón; sin cuenta atrás automática.
        modelo.ride.offersPocketMode = false
        proyeccion.instalarDiseno(en: modelo)
        // El diseño nuevo empieza en oscuro; en Moto y ajustes se puede poner claro o automático.
        if !UserDefaults.standard.bool(forKey: "tablero_oscuro_inicial") {
            UserDefaults.standard.set(true, forKey: "tablero_oscuro_inicial")
            var mapa = modelo.settings.current.map
            mapa.theme = .night
            modelo.settings.setMapPreferences(mapa)
        }
    }

    private static func carpetas() -> AppFileLocations {
        let fm = FileManager.default
        func raiz(_ d: FileManager.SearchPathDirectory) -> URL {
            (try? fm.url(for: d, in: .userDomainMask, appropriateFor: nil, create: true)) ?? fm.temporaryDirectory
        }
        let archivos = AppFileLocations(
            tripsDirectory: raiz(.applicationSupportDirectory).appendingPathComponent("trips", isDirectory: true),
            photosDirectory: raiz(.applicationSupportDirectory).appendingPathComponent("photos", isDirectory: true),
            exportsDirectory: raiz(.cachesDirectory).appendingPathComponent("exports", isDirectory: true))
        for carpeta in [archivos.tripsDirectory, archivos.photosDirectory, archivos.exportsDirectory] {
            try? fm.createDirectory(at: carpeta, withIntermediateDirectories: true)
        }
        return archivos
    }
}
