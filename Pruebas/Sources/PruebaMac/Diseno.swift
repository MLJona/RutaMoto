// SPDX-License-Identifier: AGPL-3.0-or-later
// Dibuja el tablero en situaciones difíciles de provocar en un recorrido y mide cuánto tarda.
// Uso: PruebaMac <carpeta de salida> diseno

import AppKit
import OpenCfMotoCore
import OpenCfMotoApple

private struct SinInternet: HTTPClient {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse { throw URLError(.notConnectedToInternet) }
}

@MainActor
func revisarDiseno(_ salida: URL) async -> Never {
    NavFormat.uses12HourClock = true
    let yo = GeoPoint(lat: 19.4326, lon: -99.1332) // Centro de la Ciudad de México
    let destino = Place(name: "Parque Central", lat: 19.4246, lon: -99.1112)
    let mapa = MapaVectorial(http: SmartHTTPClient(preferCellular: false))
    let sinMapa = MapaVectorial(http: SinInternet(), carpeta: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    let teselas = TileImageCache(httpClient: SmartHTTPClient(preferCellular: false))
    let puntos = (0 ... 40).map { n in TrackPoint(lat: yo.lat - 0.0002 * Double(n), lon: yo.lon + 0.00055 * Double(n)) }
    let ruta = Route(points: puntos, distanceM: 3900, durationSec: 620)

    func modelo(noche: Bool = true, rumbo: Double = 112, _ nav: NavSnapshot = NavSnapshot()) -> DashModel {
        var n = nav
        n.puck = yo
        n.puckBearingDeg = rumbo
        return DashModel(nav: n, fix: LocationFix(lat: yo.lat, lon: yo.lon, speedMps: 11, courseDeg: rumbo, accuracyM: 5, timeMs: 0),
                         isNight: noche, date: Date(), timeZone: .current, language: .es)
    }
    func navegando(_ c: HudCue, fuera: Bool = false) -> NavSnapshot {
        NavSnapshot(mode: .navTo(destino), destination: destino, route: ruta, cue: c,
                    metrics: HudMetrics(time: "10m", arrive: "12:44 pm", left: "3,9 km", statusWarning: fuera))
    }
    let casos: [(String, DashModel, MapaVectorial)] = [
        ("dia-ruta", modelo(noche: false, navegando(HudCue(dir: .slightLeft, distanceText: "350 m", text: "Avenida Fray Servando Teresa de Mier"))), mapa),
        ("dia-sin-ruta", modelo(noche: false, rumbo: 200), mapa),
        ("glorieta", modelo(rumbo: 180, navegando(HudCue(dir: .roundabout, distanceText: "80 m", text: "Avenida Paseo de la Reforma"))), mapa),
        ("desvio", modelo(rumbo: 290, navegando(HudCue(dir: .uturn, distanceText: "95 m", text: "Vuelve a la ruta"), fuera: true)), mapa),
        ("llegada", modelo(NavSnapshot(destination: destino, arrival: ArrivalCard(title: "Llegaste a Parque Central", meta: "3,9 km · 11 min"))), mapa),
        ("sin-internet", modelo(navegando(HudCue(dir: .right, distanceText: "1,2 km", text: "Calle 23"))), sinMapa),
    ]
    func dibujante(_ m: MapaVectorial?) -> DashRenderer {
        let d = DashRenderer(tileCache: m == nil ? teselas : nil)
        if let m { d.tileProvider = { m.imagen(z: $0, x: $1, y: $2, noche: $3) } }
        d.tilePlaceholderMutedNight = DashColor(rgb: ColoresMapa.noche.fondo)
        d.tilePlaceholderMutedDay = DashColor(rgb: ColoresMapa.dia.fondo)
        return d
    }
    for (nombre, m, fuente) in casos {
        let ui = DashUIController(measurer: CoreTextMeasurer())
        ui.setComposer(DisenoTablero(mapa: fuente))
        ui.update(m)
        let d = dibujante(fuente)
        for _ in 0 ..< 12 { // deja que baje y se pinte el mapa
            ui.invalidateScene()
            _ = d.makeImage(ui.displayList(now: 1), scale: 1)
            try? await Task.sleep(for: .milliseconds(250))
        }
        ui.invalidateScene()
        if let i = d.makeImage(ui.displayList(now: 2), scale: 1) {
            try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?
                .write(to: salida.appendingPathComponent("diseno-\(nombre).png"))
        }
    }
    // Botones del manillar: el primero solo muestra los controles, que se esconden solos.
    let ui = DashUIController(measurer: CoreTextMeasurer())
    ui.setComposer(DisenoTablero(mapa: mapa))
    ui.update(casos[2].1)
    func controles(_ t: Double) -> Bool { !ui.displayList(now: t).hitRegions.isEmpty }
    let antes = controles(10), primera = ui.handle(.key(.enter), now: 11)
    let bien = !antes && primera.isEmpty && controles(11.1) && controles(18) && !controles(19.5)
    print("\(bien ? "OK   " : "FALLO") manillar: los controles aparecen al presionar y se esconden solos")
    // Tiempo por imagen, con todo ya cargado: diseño original y nuevo.
    for (nombre, fuente) in [("original", nil), ("nuevo", mapa)] as [(String, MapaVectorial?)] {
        let ui = DashUIController(measurer: CoreTextMeasurer())
        if let fuente { ui.setComposer(DisenoTablero(mapa: fuente)) }
        let d = dibujante(fuente)
        func cuadro(_ n: Int) {
            var m = casos[0].1
            m.isNight = true
            m.fix?.courseDeg = 112 + Double(n % 20) / 4
            ui.update(m)
            _ = d.makeImage(ui.displayList(now: Double(n) * 5), scale: 1)
        }
        for n in 0 ..< 20 { cuadro(n); try? await Task.sleep(for: .milliseconds(200)) }
        let t = ProcessInfo.processInfo.systemUptime
        for n in 0 ..< 300 { cuadro(n) }
        let ms = (ProcessInfo.processInfo.systemUptime - t) / 300 * 1000
        print("OK    diseño \(nombre): \(String(format: "%.1f", ms)) ms por imagen · teselas sin dibujar: \(d.stats.tilesMissing)")
    }
    exit(0)
}
