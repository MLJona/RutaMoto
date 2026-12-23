// SPDX-License-Identifier: AGPL-3.0-or-later
// Lo que se ve en el tablero. Con ruta: panel fijo con la próxima vuelta y, al lado, el mapa. Sin ruta:
// mapa completo, calle actual y hora. Las medidas son para 800 × 384 y se escalan a otros tableros.

import Foundation
import OpenCfMotoCore

final class DisenoTablero: DashComposer, @unchecked Sendable {
    private struct Paleta {
        let panel, texto, suave, acento, aviso, raya, nombre, halo: DashColor
        let ruta = DashColor(rgb: 0xFF7A1A), hecha: DashColor, bordeRuta: DashColor
        static let noche = Paleta(panel: DashColor(rgb: 0x0A0C10), texto: .white, suave: DashColor(rgb: 0x9AA6B6),
                                  acento: DashColor(rgb: 0xFF9A4D), aviso: DashColor(rgb: 0xFF8A80), raya: DashColor(rgb: 0x2D3541),
                                  nombre: DashColor(rgb: 0xC3CDDB), halo: DashColor(rgb: 0x14181F),
                                  hecha: DashColor(rgb: 0x6B5343), bordeRuta: DashColor(rgb: 0x14181F))
        static let dia = Paleta(panel: .white, texto: DashColor(rgb: 0x12161C), suave: DashColor(rgb: 0x5A6472),
                                acento: DashColor(rgb: 0xB84300), aviso: DashColor(rgb: 0xB3261E), raya: DashColor(rgb: 0xD3D8DE),
                                nombre: DashColor(rgb: 0x2E3744), halo: .white,
                                hecha: DashColor(rgb: 0xC9B5A6), bordeRuta: DashColor(rgb: 0x7A3300))
    }

    private static let anchoPanel = 270.0
    private let mapa: MapaVectorial
    private let candado = NSLock()
    /// Dónde quedó cada nombre: se mantiene ahí mientras quepa, para que no salten.
    private var puestos: [String: SIMD2<Double>] = [:]
    private var calleActual: String?

    init(mapa: MapaVectorial) { self.mapa = mapa }

    // MARK: DashComposer

    var attribution: String { MapaVectorial.atribucion }

    func replaces(_ m: DashModel) -> Bool {
        m.lapTimer == nil && m.safeRect.width >= m.safeRect.height * 1.6
    }

    private static func conPanel(_ m: DashModel) -> Bool { m.navigating || m.inPreview || m.showsArrival }
    private static func escala(_ m: DashModel) -> Double { min(m.safeRect.width / 800, m.safeRect.height / 384) }
    private static func zonaMapa(_ m: DashModel) -> DashRect {
        let s = m.safeRect, p = conPanel(m) ? anchoPanel * escala(m) : 0
        return DashRect(x: s.minX + p, y: s.minY, width: s.width - p, height: s.height)
    }

    func anchor(_ m: DashModel) -> DashPoint {
        let z = Self.zonaMapa(m)
        return DashPoint(z.midX, z.minY + z.height * (conVista(m) ? 0.5 : 0.7))
    }
    private func conVista(_ m: DashModel) -> Bool { m.inPreview }

    func overviewRect(_ m: DashModel) -> DashRect {
        let e = Self.escala(m)
        return Self.zonaMapa(m).insetBy(dx: 24 * e, dy: 24 * e)
    }

    func labels(_ i: DashComposerInput) -> [DashDrawCommand] {
        guard let p = i.projection else { return [] }
        let yo = i.puck.map(p.screenPoint).map { DashRect(x: $0.x - 34, y: $0.y - 34, width: 68, height: 68) }
        return nombres(i, p, zona: i.model.safeRect.insetBy(dx: 60, dy: 40), evitar: yo.map { [$0] } ?? [], ruta: [], Self.escala(i.model))
    }

    func commands(_ i: DashComposerInput) -> [DashDrawCommand] {
        let m = i.model, e = Self.escala(m), c: Paleta = m.isNight ? .noche : .dia
        let zona = Self.zonaMapa(m)
        var d: [DashDrawCommand] = []
        if let p = i.projection { d += dibujarMapa(i, p, zona, c, e) }
        if m.showsArrival, let a = m.nav.arrival {
            d += panel(m, c, e, .manArrive, grande: nil, titulo: a.title, detalle: a.meta, i.measurer)
        } else if let v = m.nav.preview {
            d += panelVista(m, v, c, e, i.measurer)
        } else if m.navigating {
            d += panelGiro(m, c, e, i.measurer)
        } else {
            d += sinRuta(i, c, e)
        }
        return d
    }

    // MARK: Mapa

    private func dibujarMapa(_ i: DashComposerInput, _ p: MapProjection, _ zona: DashRect, _ c: Paleta, _ e: Double) -> [DashDrawCommand] {
        let m = i.model
        var d: [DashDrawCommand] = [.save, .clip(.rect(zona)), .transform(p.mapToScreen)]
        let teselas = p.visibleTiles(maxTileZoom: 19)
        for t in teselas { d.append(.tile(z: t.z, x: t.x, y: t.y, rect: t.rect, treatment: m.tileTreatment)) }

        var caminos: [DashPath] = []
        func linea(_ puntos: ArraySlice<TrackPoint>, _ color: DashColor, _ ancho: Double, borde: DashColor? = nil) {
            guard puntos.count > 1 else { return }
            let camino = DashSceneTools.routePath(puntos, projection: p)
            guard !camino.isEmpty else { return }
            if let borde { d.append(.stroke(camino, DashStroke(width: (ancho + 5) * e, color: borde))) }
            d.append(.stroke(camino, DashStroke(width: ancho * e, color: color)))
            caminos.append(camino)
        }
        if let v = m.nav.preview {
            for (n, r) in v.routes.enumerated() where n != v.selectedIndex { linea(r.points[...], c.hecha, 7, borde: c.bordeRuta) }
            if let r = v.selectedRoute { linea(r.points[...], c.ruta, 10, borde: c.bordeRuta) }
        } else if let r = m.nav.route, r.points.count > 1 {
            let k = min(max(0, m.nav.progress?.nearestIndex ?? 0), r.points.count - 1)
            if k > 0 { linea(r.points[0 ... k], c.hecha, 8) }
            linea(r.points[k...], c.ruta, 14, borde: c.bordeRuta)
        }
        let destino = m.nav.preview?.place ?? m.nav.destination
        let sinCalles = m.nav.preview.map { $0.routes.isEmpty && !$0.pinMode } ?? m.nav.showStraightLineToDestination
        if sinCalles, let yo = i.puck, let f = destino {
            d.append(.stroke(.polyline([p.mapLocal(yo), p.mapLocal(f.point)]),
                             DashStroke(width: 6 * e, color: c.ruta, dash: [14 * e, 14 * e])))
        }
        d.append(.restore)
        d += [.save, .clip(.rect(zona))]

        var ocupado: [DashRect] = []
        let yo = i.puck.map(p.screenPoint)
        if let yo { ocupado.append(DashRect(x: yo.x - 34 * e, y: yo.y - 38 * e, width: 68 * e, height: 76 * e)) }
        var fin: DashPoint?
        if let f = destino, !(f.lat == 0 && f.lon == 0) {
            let s = p.screenPoint(f.point)
            fin = s
            ocupado.append(DashRect(x: s.x - 20 * e, y: s.y - 48 * e, width: 40 * e, height: 52 * e))
        }
        let credito = DashRect(x: zona.maxX - 292 * e, y: zona.maxY - 20 * e, width: 286 * e, height: 16 * e)
        ocupado.append(credito)
        if !Self.conPanel(m) { // donde van la calle actual y la hora
            ocupado.append(DashRect(x: zona.midX - 210 * e, y: zona.maxY - 72 * e, width: 420 * e, height: 72 * e))
            ocupado.append(DashRect(x: zona.maxX - 148 * e, y: zona.minY, width: 148 * e, height: 70 * e))
        }
        let enPantalla = caminos.map { $0.applying(p.mapToScreen) }
        d += nombres(i, p, zona: zona.insetBy(dx: 6 * e, dy: 6 * e), evitar: ocupado, ruta: enPantalla, e)

        if let fin {
            let r = DashRect(x: fin.x - 20 * e, y: fin.y - 48 * e, width: 40 * e, height: 48 * e)
            d += DashIcons.commands(.destPin, in: r)
        }
        if let yo { d += flecha(yo, giro: (i.puckBearingDeg - p.bearingDeg) * .pi / 180, 1.05 * e, c) }

        let claves = Set(teselas.map { MapaVectorial.origen(.init(z: $0.z, x: $0.x, y: $0.y)) })
        let aviso: String?
        switch mapa.estado(claves) {
        case .bien: aviso = nil
        case .cargando: aviso = "Cargando mapa…"
        case .sinConexion: aviso = "Sin mapa: revisa los datos móviles"
        }
        if let aviso {
            let w = i.measurer.measure(aviso, font: DashFont(size: 22 * e, weight: .semibold)).width + 40 * e
            let r = DashRect(x: zona.midX - w / 2, y: zona.minY + 16 * e, width: w, height: 42 * e)
            d += [.fill(.roundedRect(r, radius: 8 * e), c.panel, .nonZero), texto(aviso, r, 22 * e, .semibold, c.texto, .center)]
        } else {
            d.append(texto(MapaVectorial.atribucion, credito, 11 * e, .regular, c.suave, .right))
        }
        d.append(.restore)
        return d
    }

    private func flecha(_ s: DashPoint, giro: Double, _ e: Double, _ c: Paleta) -> [DashDrawCommand] {
        let t = DashTransform.scale(e, e).concatenating(.rotation(giro)).concatenating(.translation(s.x, s.y))
        let f = DashPath.polyline([DashPoint(0, -30), DashPoint(23, 24), DashPoint(0, 11), DashPoint(-23, 24)], closed: true).applying(t)
        return [.stroke(f, DashStroke(width: 9 * e, color: DashColor(rgb: 0x14181F))), .fill(f, .white, .nonZero)]
    }

    // MARK: Nombres de calles, siempre horizontales

    private func nombres(_ i: DashComposerInput, _ p: MapProjection, zona: DashRect, evitar: [DashRect], ruta: [DashPath],
                         _ e: Double) -> [DashDrawCommand] {
        let c: Paleta = i.model.isNight ? .noche : .dia
        let claves = Set(p.visibleTiles(maxTileZoom: 19).map { MapaVectorial.origen(.init(z: $0.z, x: $0.x, y: $0.y)) })
        struct Candidata { let nombre: String, clase: Int, mundo: SIMD2<Double>, s: DashPoint, fija: Bool, d: Double }
        let mundo = p.worldSize, centro = p.centerWorld, t = p.mapToScreen
        let yo = i.puck.map(p.screenPoint) ?? zona.center
        let minima = p.zoom >= 15.5 ? ClaseVia.menor.rawValue : p.zoom >= 13.5 ? ClaseVia.media.rawValue : ClaseVia.principal.rawValue
        return candado.withLock {
            var lista: [Candidata] = []
            for k in claves {
                guard let datos = mapa.datos(k) else { continue }
                let n = Double(1 << k.z)
                for a in datos.anclas where a.clase.rawValue >= minima {
                    let w = SIMD2((Double(k.x) + a.punto.x) / n, (Double(k.y) + a.punto.y) / n)
                    let s = t.apply(DashPoint(w.x * mundo - centro.x, w.y * mundo - centro.y))
                    guard zona.contains(s) else { continue }
                    lista.append(Candidata(nombre: a.nombre, clase: a.clase.rawValue, mundo: w, s: s, fija: puestos[a.nombre] == w,
                                           d: hypot(s.x - yo.x, s.y - yo.y)))
                }
            }
            lista.sort { a, b in
                if a.fija != b.fija { return a.fija }
                if a.clase != b.clase { return a.clase > b.clase }
                return a.d != b.d ? a.d < b.d : a.nombre < b.nombre
            }
            var ocupado = evitar, vistos = Set<String>(), nuevos: [String: SIMD2<Double>] = [:], d: [DashDrawCommand] = []
            let fuente = DashFont(size: 19 * e, weight: .medium)
            for k in lista where vistos.count < 6 && !vistos.contains(k.nombre) {
                let m = i.measurer.measure(k.nombre, font: fuente), w = min(m.width, 230 * e) + 4
                let r = DashRect(x: k.s.x - w / 2, y: k.s.y - m.lineHeight / 2, width: w, height: m.lineHeight)
                let aire = r.insetBy(dx: -14 * e, dy: -10 * e)
                guard r.minX >= zona.minX, r.maxX <= zona.maxX, r.minY >= zona.minY, r.maxY <= zona.maxY,
                      !ocupado.contains(where: aire.intersects), !ruta.contains(where: { Self.cruza($0, r.insetBy(dx: -8 * e, dy: -6 * e)) })
                else { continue }
                ocupado.append(aire)
                vistos.insert(k.nombre)
                nuevos[k.nombre] = k.mundo
                let halo = 2 * e // contorno: el texto en el color del fondo, movido alrededor
                for (x, y) in [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1), (0, -1.4), (0, 1.4), (-1.4, 0), (1.4, 0)] {
                    d.append(.text(k.nombre, r.offsetBy(dx: x * halo, dy: y * halo), DashTextStyle(font: fuente, color: c.halo, alignment: .center)))
                }
                d.append(.text(k.nombre, r, DashTextStyle(font: fuente, color: c.nombre, alignment: .center)))
            }
            puestos = nuevos
            return d
        }
    }

    private static func cruza(_ camino: DashPath, _ r: DashRect) -> Bool {
        var a: DashPoint?
        for el in camino.elements {
            switch el {
            case let .move(p): a = p
            case let .line(b):
                if let a, corta(a, b, r) { return true }
                a = b
            default: break
            }
        }
        return false
    }

    /// ¿El segmento toca el rectángulo? (Liang–Barsky)
    static func corta(_ a: DashPoint, _ b: DashPoint, _ r: DashRect) -> Bool {
        var t0 = 0.0, t1 = 1.0
        let dx = b.x - a.x, dy = b.y - a.y
        for (p, q) in [(-dx, a.x - r.minX), (dx, r.maxX - a.x), (-dy, a.y - r.minY), (dy, r.maxY - a.y)] {
            if p == 0 { if q < 0 { return false } } else {
                let t = q / p
                if p < 0 { t0 = max(t0, t) } else { t1 = min(t1, t) }
                if t0 > t1 { return false }
            }
        }
        return true
    }

    // MARK: Paneles

    private func texto(_ s: String, _ r: DashRect, _ tamano: Double, _ peso: DashFontWeight, _ color: DashColor,
                       _ lado: DashTextAlignment = .left, lineas: Int = 1) -> DashDrawCommand {
        .text(s, r, DashTextStyle(font: DashFont(size: tamano, weight: peso), color: color, alignment: lado, maxLines: lineas))
    }

    /// El tamaño más grande con el que `s` cabe en `ancho`.
    private func ajustar(_ s: String, _ tamano: Double, _ peso: DashFontWeight, ancho: Double, _ medidor: any DashTextMeasurer) -> Double {
        let w = medidor.measure(s, font: DashFont(size: tamano, weight: peso)).width
        return w > ancho ? max(tamano * 0.5, tamano * ancho / w * 0.98) : tamano
    }

    private func fondoPanel(_ m: DashModel, _ c: Paleta, _ e: Double) -> (DashRect, DashDrawCommand) {
        let s = m.safeRect, r = DashRect(x: s.minX, y: s.minY, width: Self.anchoPanel * e, height: s.height)
        return (r, .fill(.rect(r), c.panel, .nonZero))
    }

    private func dato(_ nombre: String, _ valor: String, _ r: DashRect, _ c: Paleta, _ e: Double, _ medidor: any DashTextMeasurer) -> [DashDrawCommand] {
        [texto(nombre, DashRect(x: r.x, y: r.y, width: r.width, height: 24 * e), 18 * e, .regular, c.suave),
         texto(valor, DashRect(x: r.x, y: r.y + 24 * e, width: r.width, height: 40 * e),
               ajustar(valor, 29 * e, .semibold, ancho: r.width, medidor), .semibold, c.texto)]
    }

    private func pie(_ a: (String, String), _ b: (String, String), _ r: DashRect, _ c: Paleta, _ e: Double,
                     _ medidor: any DashTextMeasurer) -> [DashDrawCommand] {
        let y = r.maxY - 82 * e, x = r.minX + 22 * e
        return [.fill(.rect(DashRect(x: x, y: y - 10 * e, width: r.width - 44 * e, height: 2 * e)), c.raya, .nonZero)]
            + dato(a.0, a.1, DashRect(x: x, y: y, width: 118 * e, height: 70 * e), c, e, medidor)
            + dato(b.0, b.1, DashRect(x: x + 130 * e, y: y, width: 106 * e, height: 70 * e), c, e, medidor)
    }

    private func panelGiro(_ m: DashModel, _ c: Paleta, _ e: Double, _ medidor: any DashTextMeasurer) -> [DashDrawCommand] {
        let (r, fondo) = fondoPanel(m, c, e)
        let x = r.minX + 22 * e, w = r.width - 40 * e
        let giro = m.nav.cue ?? HudCue(dir: .straight, distanceText: "GPS", text: "")
        let calle = giro.text.isEmpty ? DashStrings.maneuverWord(giro.dir, m.language) : giro.text
        let fuera = m.nav.metrics.statusWarning
        return [fondo]
            + DashIcons.commands(DashIcons.icon(for: giro.dir), in: DashRect(x: x - 8 * e, y: r.minY + 14 * e, width: 118 * e, height: 118 * e), tint: c.texto)
            + [texto(giro.distanceText, DashRect(x: x, y: r.minY + 134 * e, width: w, height: 70 * e),
                     ajustar(giro.distanceText, 60 * e, .bold, ancho: w, medidor), .bold, c.texto),
               texto(TeselaVectorial.abreviar(calle), DashRect(x: x, y: r.minY + 206 * e, width: w, height: 76 * e), 26 * e, .semibold,
                     fuera ? c.aviso : c.acento, lineas: 2)]
            + pie(("Llegada", m.nav.metrics.arrive), ("Faltan", m.nav.metrics.left), r, c, e, medidor)
    }

    private func panelVista(_ m: DashModel, _ v: RoutePreview, _ c: Paleta, _ e: Double, _ medidor: any DashTextMeasurer) -> [DashDrawCommand] {
        let (r, fondo) = fondoPanel(m, c, e)
        let x = r.minX + 22 * e, w = r.width - 40 * e
        var d = [fondo, texto("Destino", DashRect(x: x, y: r.minY + 24 * e, width: w, height: 28 * e), 20 * e, .regular, c.suave),
                 texto(v.place.name, DashRect(x: x, y: r.minY + 54 * e, width: w, height: 112 * e), 30 * e, .bold, c.texto, lineas: 3),
                 texto(v.loading ? "Calculando ruta…" : "Pulsa Ir en el iPhone",
                       DashRect(x: x, y: r.minY + 180 * e, width: w, height: 70 * e), 24 * e, .semibold, c.acento, lineas: 2)]
        if let ruta = v.selectedRoute, ruta.distanceM > 0 {
            let min = Int((ruta.durationSec / 60).rounded(.up))
            let tiempo = min >= 60 ? "\(min / 60) h \(min % 60)" : "\(min) min"
            let km = m.units == .imperial ? String(format: "%.1f mi", ruta.distanceM / 1609.344) : String(format: "%.1f km", ruta.distanceM / 1000)
                .replacingOccurrences(of: ".", with: m.language == .es ? "," : ".")
            d += pie(("Tiempo", tiempo), ("Distancia", km), r, c, e, medidor)
        }
        return d
    }

    private func panel(_ m: DashModel, _ c: Paleta, _ e: Double, _ icono: DashIcon, grande: String?, titulo: String, detalle: String,
                       _ medidor: any DashTextMeasurer) -> [DashDrawCommand] {
        let (r, fondo) = fondoPanel(m, c, e)
        let x = r.minX + 22 * e, w = r.width - 40 * e
        return [fondo] + DashIcons.commands(icono, in: DashRect(x: x - 8 * e, y: r.minY + 24 * e, width: 110 * e, height: 110 * e), tint: c.texto)
            + [texto(titulo, DashRect(x: x, y: r.minY + 150 * e, width: w, height: 112 * e), 30 * e, .bold, c.texto, lineas: 3),
               texto(detalle, DashRect(x: x, y: r.minY + 272 * e, width: w, height: 84 * e), 22 * e, .regular, c.suave, lineas: 3)]
    }

    // MARK: Sin ruta

    private func sinRuta(_ i: DashComposerInput, _ c: Paleta, _ e: Double) -> [DashDrawCommand] {
        let m = i.model, z = m.safeRect
        let reloj = DashRect(x: z.maxX - 142 * e, y: z.minY + 16 * e, width: 126 * e, height: 44 * e)
        var d: [DashDrawCommand] = [.fill(.roundedRect(reloj, radius: 8 * e), c.panel, .nonZero),
                                    texto(DashFormat.clock(m.date, timeZone: m.timeZone), reloj, 26 * e, .semibold, c.texto, .center)]
        let calle = i.puck == nil ? "Buscando GPS…" : calle(i)
        if let calle {
            let t = min(400 * e, i.measurer.measure(calle, font: DashFont(size: 26 * e, weight: .semibold)).width + 4)
            let r = DashRect(x: z.midX - t / 2 - 22 * e, y: z.maxY - 64 * e, width: t + 44 * e, height: 48 * e)
            d += [.fill(.roundedRect(r, radius: 8 * e), c.panel, .nonZero), texto(calle, r.insetBy(dx: 20 * e, dy: 0), 26 * e, .semibold, c.texto, .center)]
        }
        return d
    }

    /// La calle más cercana (a menos de 30 m); en marcha, solo las que van en la misma dirección.
    private func calle(_ i: DashComposerInput) -> String? {
        guard let yo = i.puck else { return nil }
        let z = MapaVectorial.zoomMaximo, n = Double(1 << z)
        let w = MapProjection.worldPoint(yo, zoom: 0, tileSize: 1)
        let k = MapaVectorial.Clave(z: z, x: Int(w.x * n), y: Int(w.y * n))
        guard let datos = mapa.datos(k) else { return candado.withLock { calleActual } }
        let p = SIMD2(w.x * n - Double(k.x), w.y * n - Double(k.y))
        let metros = 40_075_017 * cos(yo.lat * .pi / 180) / n
        let rumbo: SIMD2<Double>? = (i.model.fix?.isMoving ?? false)
            ? SIMD2(sin(i.puckBearingDeg * .pi / 180), -cos(i.puckBearingDeg * .pi / 180)) : nil
        return candado.withLock {
            var mejor: (String, Double)?
            for c in datos.calles {
                for (a, b) in zip(c.puntos, c.puntos.dropFirst()) {
                    let v = b - a, l2 = (v * v).sum()
                    guard l2 > 0 else { continue }
                    let t = min(1, max(0, ((p - a) * v).sum() / l2)), q = a + v * t - p
                    var dist = (q * q).sum().squareRoot() * metros
                    if let rumbo, abs((v * rumbo).sum()) / l2.squareRoot() < 0.7 { dist += 25 }
                    if c.nombre == calleActual { dist -= 6 }
                    if dist < 30, dist < mejor?.1 ?? .infinity { mejor = (c.nombre, dist) }
                }
            }
            calleActual = mejor?.0
            return calleActual
        }
    }
}
