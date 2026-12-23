// SPDX-License-Identifier: AGPL-3.0-or-later
// Textos en español e iconos que comparten las pantallas.

import SwiftUI
import OpenCfMotoAppModel
import OpenCfMotoCore

enum Textos {
    @MainActor
    static func estado(_ c: ConnectionModel) -> String {
        switch c.linkLossNotice {
        case .bikeOffWhileStopped?: return "Moto apagada · se reconecta sola"
        case .dashAwayWhileStopped?: return "Esperando al tablero · se reconecta solo"
        case .droppedWhileMoving?, nil: break
        }
        switch c.phase {
        case .idle, .stopped: return "Sin conectar"
        case .joiningWifi: return "Conectando al Wi-Fi de la moto…"
        case .linking: return "Enlazando con el tablero…"
        case .streaming, .mirroring: return "En el tablero"
        case .reconnecting: return "Reconectando…"
        case .waitingForBike: return "Esperando a la moto…"
        case .error: return "No se pudo conectar"
        }
    }

    /// El buscador puede poner una ciudad lejana de nombre parecido por delante del lugar buscado:
    /// primero van los que se llaman exactamente así, sin cambiar el resto del orden.
    static func ordenar(_ lugares: [Place], para consulta: String) -> [Place] {
        func limpio(_ t: String) -> String {
            t.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        let buscado = limpio(consulta)
        return lugares.filter { limpio($0.name) == buscado } + lugares.filter { limpio($0.name) != buscado }
    }

    @MainActor
    static func color(_ c: ConnectionModel) -> Color {
        c.linkLossNotice?.isQuiet == true ? Theme.idle : Theme.tint(for: c.phase)
    }

    static func categoria(_ etiqueta: String) -> String {
        switch etiqueta {
        case "Fuel": return "Gasolina"
        case "Cafe": return "Café"
        case "Food": return "Comida"
        case "Parking": return "Parqueadero"
        case "ATM": return "Cajero"
        case "Viewpoint": return "Mirador"
        default: return etiqueta
        }
    }

    static func titulo(_ problema: ConnectionIssue) -> String {
        switch problema {
        case .noBikePaired: return "Falta vincular la moto"
        case .portsInUse: return "Otra app usa la conexión"
        case .localNetworkDenied: return "Falta el permiso de red local"
        case .wifiUnavailable: return "Activa el Wi-Fi"
        case .wifiJoinFailed: return "No se pudo entrar al Wi-Fi de la moto"
        case .dashNotFound, .dashNotFoundOnUnconfirmedWifi: return "No aparece el tablero"
        case .lostLink: return "Se perdió la conexión"
        case .other: return "Problema de conexión"
        }
    }

    static func detalle(_ problema: ConnectionIssue) -> String {
        switch problema {
        case .noBikePaired:
            return "Escanea el QR que muestra MotoPlay en el tablero."
        case .portsInUse:
            return "Cierra la app oficial de CFMOTO o EasyConnection desde el selector de apps y vuelve a intentarlo."
        case .localNetworkDenied:
            return "Actívalo en Ajustes ▸ RutaMoto ▸ Red local. Sin él, el iPhone no puede hablar con el tablero."
        case .wifiUnavailable:
            return "La moto se conecta por Wi-Fi. Actívalo en el Centro de control y vuelve a intentarlo."
        case .wifiJoinFailed(let mensaje), .other(let mensaje):
            return mensaje
        case .dashNotFound:
            return "Deja abierta en el tablero la pantalla de MotoPlay con el QR y vuelve a intentarlo."
        case .dashNotFoundOnUnconfirmedWifi(let red):
            return "Comprueba que el iPhone esté en la red «\(red)» y que el tablero muestre el QR de MotoPlay."
        case .lostLink:
            return "El tablero dejó de responder. Comprueba que la moto esté encendida y en MotoPlay."
        }
    }
}

extension View {
    /// Título en línea en iPhone; en macOS (solo pruebas) no existe.
    @ViewBuilder
    func tituloEnLinea(_ titulo: String) -> some View {
        #if os(iOS)
        navigationTitle(Text(verbatim: titulo)).navigationBarTitleDisplayMode(.inline)
        #else
        navigationTitle(Text(verbatim: titulo))
        #endif
    }
}
