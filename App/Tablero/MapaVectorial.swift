// SPDX-License-Identifier: AGPL-3.0-or-later
// Mapa del tablero: descarga datos de calles (OpenFreeMap), los guarda en disco y los convierte en
// teselas limpias, sin letras. Los nombres se escriben aparte (DisenoTablero) para que nunca giren.
// Todo con CPU: también funciona cuando iOS no deja usar la GPU.

import Compression
import CoreGraphics
import Foundation
import OpenCfMotoCore

struct ColoresMapa: Sendable {
    let fondo, verde, agua, sendero, menor, media, principal, autopista: UInt32
    static let noche = ColoresMapa(fondo: 0x14181F, verde: 0x17231F, agua: 0x16293C, sendero: 0x222933, menor: 0x2D3541,
                                   media: 0x394353, principal: 0x4A566A, autopista: 0x5A6880)
    static let dia = ColoresMapa(fondo: 0xE4E6E9, verde: 0xCFE0CD, agua: 0xAFCBE3, sendero: 0xF0F1F3, menor: 0xFFFFFF,
                                 media: 0xFFFFFF, principal: 0xFFF3D6, autopista: 0xFFE3A6)
    func via(_ c: ClaseVia) -> UInt32 {
        switch c {
        case .sendero: return sendero
        case .menor: return menor
        case .media: return media
        case .principal: return principal
        case .autopista: return autopista
        }
    }
}

final class MapaVectorial: @unchecked Sendable {
    struct Clave: Hashable, Sendable { let z: Int, x: Int, y: Int }
    private struct ClaveImagen: Hashable { let t: Clave, noche: Bool }
    enum Estado: Sendable { case bien, cargando, sinConexion }

    static let zoomMaximo = 14
    static let atribucion = "OpenFreeMap © OpenMapTiles · © OpenStreetMap"
    private static let indice = URL(string: "https://tiles.openfreemap.org/planet")!
    private static let lado = 512
    private static let maxImagenes = 72, maxTeselas = 24, maxDescargas = 3
    private static let maxDisco = 150 << 20, maxEdad: TimeInterval = 45 * 86400

    private let http: HTTPClient
    private let carpeta: URL
    private let cola = DispatchQueue(label: "rutamoto.mapa", qos: .userInitiated)
    private let candado = NSLock()
    // Bajo el candado:
    private var teselas: [Clave: (t: TeselaVectorial, uso: UInt64)] = [:]
    private var imagenes: [ClaveImagen: (i: CGImage, uso: UInt64)] = [:]
    private var pintando: Set<ClaveImagen> = []
    private var cargando: Set<Clave> = []
    private var pendientes: [Clave] = []
    private var descargas = 0
    private var fallos: [Clave: (hasta: TimeInterval, veces: Int)] = [:]
    private var plantilla: String?
    private var turno: UInt64 = 0
    private var alCambiar: (@Sendable () -> Void)?

    init(http: HTTPClient, carpeta: URL? = nil) {
        self.http = http
        self.carpeta = carpeta ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("mapa-tablero", isDirectory: true)
        let c = self.carpeta
        DispatchQueue.global(qos: .utility).async { Self.limpiar(c) }
    }

    /// Se llama desde cualquier hilo cuando hay más mapa que dibujar.
    func alCargar(_ f: @escaping @Sendable () -> Void) { candado.withLock { alCambiar = f } }

    // MARK: Consulta (hilo de dibujo: nunca espera)

    /// La tesela con datos de `k`, o nil y la pide.
    func datos(_ k: Clave) -> TeselaVectorial? {
        candado.withLock {
            turno += 1
            if let t = teselas[k]?.t { teselas[k]?.uso = turno; return t }
            pedir(k)
            return nil
        }
    }

    static func origen(_ k: Clave) -> Clave {
        let d = max(0, k.z - zoomMaximo)
        return Clave(z: k.z - d, x: k.x >> d, y: k.y >> d)
    }

    func imagen(z: Int, x: Int, y: Int, noche: Bool) -> CGImage? {
        let c = ClaveImagen(t: Clave(z: z, x: x, y: y), noche: noche)
        return candado.withLock {
            turno += 1
            if let i = imagenes[c]?.i { imagenes[c]?.uso = turno; return i }
            let o = Self.origen(c.t)
            if let t = teselas[o]?.t {
                teselas[o]?.uso = turno
                pintar(c, t)
            } else {
                pedir(o)
            }
            // Mientras tanto, el mismo trozo de una tesela más lejana.
            for n in 1 ... 3 where z - n >= 0 {
                let p = ClaveImagen(t: Clave(z: z - n, x: x >> n, y: y >> n), noche: noche)
                guard let i = imagenes[p]?.i else { continue }
                let m = (1 << n) - 1, l = CGFloat(i.width) / CGFloat(1 << n)
                return i.cropping(to: CGRect(x: CGFloat(x & m) * l, y: CGFloat(y & m) * l, width: l, height: l))
            }
            return nil
        }
    }

    func estado(_ claves: Set<Clave>) -> Estado {
        candado.withLock {
            if claves.isEmpty || claves.contains(where: { teselas[$0] != nil }) { return .bien }
            return claves.allSatisfy { fallos[$0] != nil } ? .sinConexion : .cargando
        }
    }

    // MARK: Pintar teselas

    private func pintar(_ c: ClaveImagen, _ t: TeselaVectorial) { // con candado
        guard pintando.insert(c).inserted else { return }
        cola.async { [self] in
            let i = Self.dibujar(t, c.t, c.noche ? .noche : .dia)
            let f = candado.withLock { () -> (@Sendable () -> Void)? in
                pintando.remove(c)
                guard let i else { return nil }
                turno += 1
                imagenes[c] = (i, turno)
                if imagenes.count > Self.maxImagenes, let v = imagenes.min(by: { $0.value.uso < $1.value.uso })?.key {
                    imagenes[v] = nil
                }
                return alCambiar
            }
            f?()
        }
    }

    /// Ancho de una calle en píxeles del tablero.
    static func ancho(_ c: ClaseVia, z: Int) -> Double {
        let base = [12: 0.8, 13: 1.4, 14: 2.4, 15: 4, 16: 6.5, 17: 9.5, 18: 14, 19: 20][min(19, max(12, z))]!
        switch c {
        case .sendero: return z < 14 ? 0 : base * 0.5
        case .menor: return z < 13 ? 0 : base
        case .media: return base * 1.35
        case .principal: return max(1.6, base * 1.7)
        case .autopista: return max(2.2, base * 2)
        }
    }

    static func dibujar(_ t: TeselaVectorial, _ k: Clave, _ col: ColoresMapa) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: lado, height: lado, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        func color(_ v: UInt32) -> CGColor {
            CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        }
        let L = CGFloat(lado), o = origen(k), d = k.z - o.z, n = CGFloat(1 << d)
        ctx.setFillColor(color(col.fondo))
        ctx.fill(CGRect(x: 0, y: 0, width: L, height: L))
        // Tesela 0…1 (y hacia abajo) → píxeles de esta parte.
        ctx.translateBy(x: 0, y: L)
        ctx.scaleBy(x: L * n, y: -L * n)
        ctx.translateBy(x: -CGFloat(k.x - o.x << d) / n, y: -CGFloat(k.y - o.y << d) / n)
        let px = 2 / (L * n) // un píxel del tablero son 2 de la tesela
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for (p, c) in [(t.verde, col.verde), (t.agua, col.agua)] where !p.isEmpty {
            ctx.addPath(p); ctx.setFillColor(color(c)); ctx.fillPath(using: .evenOdd)
        }
        func trazo(_ p: CGPath, _ c: UInt32, _ w: Double) {
            guard w > 0 else { return }
            ctx.addPath(p); ctx.setStrokeColor(color(c)); ctx.setLineWidth(CGFloat(w) * px); ctx.strokePath()
        }
        trazo(t.rios, col.agua, k.z >= 14 ? 3 : 1.5)
        for c in ClaseVia.allCases { // un borde del color del fondo separa las calles grandes de las chicas
            guard let p = t.vias[c] else { continue }
            let w = ancho(c, z: k.z)
            if c.rawValue >= ClaseVia.media.rawValue, k.z >= 15 { trazo(p, col.fondo, w + 3) }
            trazo(p, col.via(c), w)
        }
        return ctx.makeImage()
    }

    // MARK: Cargar

    private func pedir(_ k: Clave) { // con candado
        let lados = 1 << max(0, min(k.z, 30))
        guard k.z >= 0, k.x >= 0, k.y >= 0, k.x < lados, k.y < lados, !cargando.contains(k),
              (fallos[k]?.hasta ?? 0) <= ProcessInfo.processInfo.systemUptime else { return }
        cargando.insert(k)
        cola.async { [self] in
            if let d = try? Data(contentsOf: archivo(k)), let t = TeselaVectorial(d) { terminar(k, t); return }
            candado.withLock { pendientes.append(k) }
            bombear()
        }
    }

    private func bombear() {
        while let k = candado.withLock({ () -> Clave? in
            guard descargas < Self.maxDescargas, let k = pendientes.popLast() else { return nil } // la más reciente primero
            descargas += 1
            return k
        }) {
            Task.detached(priority: .userInitiated) { [self] in
                let t = await descargar(k)
                candado.withLock { descargas -= 1 }
                terminar(k, t)
                bombear()
            }
        }
    }

    private func terminar(_ k: Clave, _ t: TeselaVectorial?) {
        let f = candado.withLock { () -> (@Sendable () -> Void)? in
            cargando.remove(k)
            turno += 1
            if let t {
                fallos[k] = nil
                teselas[k] = (t, turno)
                if teselas.count > Self.maxTeselas, let v = teselas.min(by: { $0.value.uso < $1.value.uso })?.key { teselas[v] = nil }
            } else {
                let v = (fallos[k]?.veces ?? 0) + 1
                fallos[k] = (ProcessInfo.processInfo.systemUptime + min(60, 3 * pow(2, Double(min(v, 5) - 1))), v)
            }
            return alCambiar
        }
        f?()
    }

    private func descargar(_ k: Clave) async -> TeselaVectorial? {
        for intento in 0 ..< 2 {
            guard let p = await direccion(renovar: intento > 0),
                  let url = URL(string: p.replacingOccurrences(of: "{z}", with: "\(k.z)")
                      .replacingOccurrences(of: "{x}", with: "\(k.x)").replacingOccurrences(of: "{y}", with: "\(k.y)")),
                  url.scheme == "https", let r = try? await http.send(Self.peticion(url)) else { return nil }
            if r.status == 404 || r.status == 410 { continue } // el servidor retiró esa edición del mapa
            guard r.isSuccess, let d = Self.descomprimir(r.body), let t = TeselaVectorial(d) else {
                Log.shared.throttled("mapa-tablero", interval: 30, .warn, "MAPA", "tesela rechazada: HTTP \(r.status)")
                return nil
            }
            try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
            try? d.write(to: archivo(k), options: .atomic)
            return t
        }
        return nil
    }

    /// La edición actual del mapa: su dirección cambia cada pocos días.
    private func direccion(renovar: Bool) async -> String? {
        if !renovar, let p = candado.withLock({ plantilla }) { return p }
        struct Indice: Decodable { let tiles: [String] }
        guard let r = try? await http.send(Self.peticion(Self.indice)), r.isSuccess,
              let d = Self.descomprimir(r.body), let p = try? JSONDecoder().decode(Indice.self, from: d).tiles.first else { return nil }
        candado.withLock { plantilla = p }
        return p
    }

    private static func peticion(_ url: URL) -> HTTPRequest {
        HTTPRequest(url: url, headers: ["User-Agent": "RutaMoto/0.1"], timeout: 20)
    }

    /// Quita gzip si la conexión no lo hizo.
    static func descomprimir(_ d: Data) -> Data? {
        let b = [UInt8](d)
        guard b.count > 18, b[0] == 0x1F, b[1] == 0x8B else { return d }
        var i = 10
        if b[3] & 4 != 0 { i += 2 + Int(b[10]) + Int(b[11]) << 8 }
        for bit: UInt8 in [8, 16] where b[3] & bit != 0 {
            while i < b.count, b[i] != 0 { i += 1 }
            i += 1
        }
        if b[3] & 2 != 0 { i += 2 }
        let total = b.suffix(4).enumerated().reduce(0) { $0 + Int($1.element) << (8 * $1.offset) }
        guard i < b.count - 8, total > 0, total < 32 << 20 else { return nil }
        var fuera = [UInt8](repeating: 0, count: total)
        let n = b[i...].withUnsafeBufferPointer { compression_decode_buffer(&fuera, total, $0.baseAddress!, $0.count, nil, COMPRESSION_ZLIB) }
        return n == total ? Data(fuera) : nil
    }

    // MARK: Disco

    private func archivo(_ k: Clave) -> URL { carpeta.appendingPathComponent("\(k.z)-\(k.x)-\(k.y).pbf") }

    private static func limpiar(_ carpeta: URL) {
        let fm = FileManager.default
        let campos: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let todos = ((try? fm.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: Array(campos))) ?? [])
            .filter { $0.pathExtension == "pbf" }
            .compactMap { u in (try? u.resourceValues(forKeys: campos)).map { (u, $0.contentModificationDate ?? .distantPast, $0.fileSize ?? 0) } }
            .sorted { $0.1 > $1.1 }
        var suma = 0
        for (u, fecha, n) in todos {
            suma += n
            if suma > maxDisco || Date().timeIntervalSince(fecha) > maxEdad { try? fm.removeItem(at: u) }
        }
    }
}
