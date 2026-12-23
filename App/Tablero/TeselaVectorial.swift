// SPDX-License-Identifier: AGPL-3.0-or-later
// Lee una tesela vectorial (Mapbox Vector Tile, esquema OpenMapTiles) y guarda solo lo que dibuja el
// tablero: calles, nombres de calle, agua y parques. Sin edificios, comercios ni números de casa.

import CoreGraphics
import Foundation

enum ClaseVia: Int, CaseIterable, Sendable {
    case sendero, menor, media, principal, autopista
    init?(_ s: String) {
        switch s {
        case "motorway", "motorway_construction": self = .autopista
        case "trunk", "primary": self = .principal
        case "secondary", "tertiary": self = .media
        case "minor", "service", "busway": self = .menor
        case "track": self = .sendero
        default: return nil
        }
    }
}

/// Coordenadas dentro de la tesela: 0…1, con y hacia abajo.
final class TeselaVectorial: @unchecked Sendable {
    struct Calle: Sendable {
        let nombre: String
        let clase: ClaseVia
        let puntos: [SIMD2<Double>]
    }
    /// Sitio fijo donde puede ir un nombre.
    struct Ancla: Sendable {
        let nombre: String
        let clase: ClaseVia
        let punto: SIMD2<Double>
    }

    private(set) var agua = CGMutablePath()
    private(set) var rios = CGMutablePath()
    private(set) var verde = CGMutablePath()
    private(set) var vias: [ClaseVia: CGMutablePath] = [:]
    private(set) var calles: [Calle] = []
    private(set) var anclas: [Ancla] = []

    init?(_ datos: Data) {
        let bytes = [UInt8](datos)
        var r = Lector(bytes, 0, bytes.count)
        var capas = 0
        while let (campo, tipo) = r.clave() {
            if campo == 3, tipo == 2, let c = r.bloque() { capas += 1; capa(c) } else if !r.saltar(tipo) { return nil }
        }
        if r.roto || capas == 0 { return nil }
    }

    // MARK: Lectura

    private enum Valor { case texto(String), otro }

    private func capa(_ bloque: Lector) {
        var r = bloque
        var nombre = "", claves: [String] = [], valores: [Valor] = [], elementos: [Lector] = [], extension_ = 4096.0
        while let (campo, tipo) = r.clave() {
            switch (campo, tipo) {
            case (1, 2): nombre = r.texto() ?? ""
            case (2, 2): if let b = r.bloque() { elementos.append(b) }
            case (3, 2): claves.append(r.texto() ?? "")
            case (4, 2): valores.append(r.bloque().map(Self.valor) ?? .otro)
            case (5, 0): extension_ = max(1, Double(r.varint() ?? 4096))
            default: if !r.saltar(tipo) { return }
            }
        }
        guard ["water", "waterway", "park", "landcover", "transportation", "transportation_name"].contains(nombre) else { return }
        for e in elementos { elemento(e, capa: nombre, claves, valores, 1 / extension_) }
    }

    private static func valor(_ bloque: Lector) -> Valor {
        var r = bloque
        while let (campo, tipo) = r.clave() {
            if campo == 1, tipo == 2 { return .texto(r.texto() ?? "") }
            if !r.saltar(tipo) { break }
        }
        return .otro
    }

    private func elemento(_ bloque: Lector, capa: String, _ claves: [String], _ valores: [Valor], _ escala: Double) {
        var r = bloque
        var clase = "", nombre = "", geometria: Lector?, tipoGeo: UInt64 = 0
        while let (campo, tipo) = r.clave() {
            switch (campo, tipo) {
            case (2, 2):
                guard var t = r.bloque() else { return }
                while let k = t.varint(), let v = t.varint() {
                    guard k < claves.count, v < valores.count, case let .texto(s) = valores[Int(v)] else { continue }
                    if claves[Int(k)] == "class" { clase = s } else if claves[Int(k)] == "name" { nombre = s }
                }
            case (3, 0): tipoGeo = r.varint() ?? 0
            case (4, 2): geometria = r.bloque()
            default: if !r.saltar(tipo) { return }
            }
        }
        guard let geometria else { return }
        switch capa {
        case "water" where tipoGeo == 3: Self.lineas(geometria, escala).forEach { Self.agregar($0, a: agua, cerrar: true) }
        case "waterway": Self.lineas(geometria, escala).forEach { Self.agregar($0, a: rios) }
        case "park" where tipoGeo == 3, "landcover" where tipoGeo == 3 && (clase == "wood" || clase == "grass"):
            Self.lineas(geometria, escala).forEach { Self.agregar($0, a: verde, cerrar: true) }
        case "transportation" where tipoGeo == 2:
            guard let c = ClaseVia(clase) else { return }
            let camino = vias[c] ?? CGMutablePath()
            vias[c] = camino
            Self.lineas(geometria, escala).forEach { Self.agregar($0, a: camino) }
        case "transportation_name" where tipoGeo == 2 && !nombre.isEmpty:
            guard let c = ClaseVia(clase) else { return }
            for l in Self.lineas(geometria, escala) where l.count > 1 {
                calles.append(Calle(nombre: nombre, clase: c, puntos: l))
                anclar(l, Self.abreviar(nombre), c)
            }
        default: break
        }
    }

    /// Un sitio cada 1/16 de tesela (unos 150 m en z14), o el centro si la calle es corta.
    private func anclar(_ l: [SIMD2<Double>], _ nombre: String, _ clase: ClaseVia) {
        let paso = 1.0 / 16
        let largos = zip(l, l.dropFirst()).map { a, b in ((b - a) * (b - a)).sum().squareRoot() }
        let total = largos.reduce(0, +)
        let n = max(1, Int(total / paso))
        var objetivo = total / Double(n) / 2, avance = 0.0
        for (i, d) in largos.enumerated() {
            while d > 0, objetivo <= avance + d, objetivo < total {
                let p = l[i] + (l[i + 1] - l[i]) * ((objetivo - avance) / d)
                if p.x >= 0, p.x < 1, p.y >= 0, p.y < 1 { anclas.append(Ancla(nombre: nombre, clase: clase, punto: p)) }
                objetivo += total / Double(n)
            }
            avance += d
        }
    }

    static func abreviar(_ s: String) -> String {
        for (largo, corto) in [("Avenida ", "Av. "), ("Boulevard ", "Blvd. "), ("Bulevar ", "Blvd. "), ("Prolongación ", "Prol. "),
                               ("Calzada ", "Calz. "), ("Carretera ", "Carr. "), ("Autopista ", "Autop. ")] where s.hasPrefix(largo) {
            return corto + s.dropFirst(largo.count)
        }
        return s
    }

    private static func agregar(_ l: [SIMD2<Double>], a camino: CGMutablePath, cerrar: Bool = false) {
        guard l.count > 1 else { return }
        camino.addLines(between: l.map { CGPoint(x: $0.x, y: $0.y) })
        if cerrar { camino.closeSubpath() }
    }

    private static func lineas(_ bloque: Lector, _ escala: Double) -> [[SIMD2<Double>]] {
        var r = bloque, x = 0, y = 0
        var todas: [[SIMD2<Double>]] = [], actual: [SIMD2<Double>] = []
        func zz(_ v: UInt64) -> Int { Int(truncatingIfNeeded: (v >> 1)) ^ -Int(v & 1) }
        while let orden = r.varint() {
            let id = orden & 7
            guard id == 1 || id == 2 else { continue } // 7 = cerrar
            for _ in 0 ..< min(orden >> 3, 1 << 20) {
                guard let dx = r.varint(), let dy = r.varint() else { break }
                x &+= zz(dx); y &+= zz(dy)
                if id == 1 {
                    if !actual.isEmpty { todas.append(actual) }
                    actual = []
                }
                actual.append(SIMD2(Double(x), Double(y)) * escala)
            }
        }
        if !actual.isEmpty { todas.append(actual) }
        return todas
    }
}

/// Lector mínimo de protobuf. Nunca lee fuera de sus límites.
private struct Lector {
    let b: [UInt8]
    var i: Int
    let fin: Int
    var roto = false
    init(_ b: [UInt8], _ i: Int, _ fin: Int) { self.b = b; self.i = i; self.fin = fin }

    mutating func varint() -> UInt64? {
        var v: UInt64 = 0, s: UInt64 = 0
        while i < fin, s < 64 {
            let c = b[i]; i += 1
            v |= UInt64(c & 0x7F) << s
            if c < 0x80 { return v }
            s += 7
        }
        if s > 0 { roto = true }
        return nil
    }
    mutating func clave() -> (Int, Int)? { varint().map { (Int(truncatingIfNeeded: $0 >> 3), Int($0 & 7)) } }
    mutating func bloque() -> Lector? {
        guard let n = varint(), n <= UInt64(fin - i) else { roto = true; return nil }
        let r = Lector(b, i, i + Int(n))
        i += Int(n)
        return r
    }
    mutating func texto() -> String? { bloque().map { String(decoding: b[$0.i ..< $0.fin], as: UTF8.self) } }
    mutating func saltar(_ tipo: Int) -> Bool {
        switch tipo {
        case 0: return varint() != nil
        case 1: i += 8
        case 2: return bloque() != nil
        case 5: i += 4
        default: roto = true; return false
        }
        if i > fin { i = fin; roto = true; return false }
        return true
    }
}
