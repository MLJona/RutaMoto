// SPDX-License-Identifier: AGPL-3.0-or-later
// Tarjetas de la pantalla principal.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

/// Conectar / Detener. Con el tablero en vivo ofrece además el modo bolsillo.
struct BotonConexion: View {
    @Environment(AppModel.self) private var modelo

    var body: some View {
        let conexion = modelo.connection
        if conexion.phase.isLive {
            HStack(spacing: 10) {
                Button { modelo.ride.enterRideMode() } label: { Label("Modo bolsillo", systemImage: "iphone.slash") }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.live))
                Button("Detener") { conexion.stop() }
                    .buttonStyle(StopButtonStyle())
                    .frame(maxWidth: 120)
            }
        } else if conexion.phase.showsStop {
            HStack(spacing: 12) {
                ProgressView()
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Textos.estado(conexion)).font(.subheadline.weight(.semibold))
                    if !conexion.detail.isEmpty {
                        Text(verbatim: conexion.detail).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
                Button("Cancelar") { conexion.stop() }
                    .buttonStyle(TonalButtonStyle())
                    .frame(maxWidth: 110)
            }
        } else {
            Button { conexion.connect() } label: {
                Label(modelo.garage.selected == nil ? "Vincular mi moto" : "Conectar al tablero",
                      systemImage: modelo.garage.selected == nil ? "qrcode.viewfinder" : "link")
            }
            .buttonStyle(PrimaryButtonStyle())
        }
    }
}

struct TarjetaRutas: View {
    @Environment(AppModel.self) private var modelo
    let previa: RoutePreview

    var body: some View {
        let nav = modelo.navigation
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: previa.place.name).font(.title3.weight(.bold)).lineLimit(2)
                    Text(verbatim: previa.loading ? "Calculando la ruta…" : previa.meta)
                        .font(.subheadline).foregroundStyle(Theme.textSecondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                Menu {
                    Button("Guardar en favoritos", systemImage: "star") { nav.saveFavorite(previa.place) }
                    Button("Usar como casa", systemImage: "house") { nav.setHome(previa.place) }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Más opciones"))
                .fixedSize()
            }
            if !previa.loading, previa.selectedRoute?.isStraightLine == true {
                Label("No encontré ruta por calles. El tablero mostraría solo una línea recta.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(NavigateColors.warning)
            }
            if previa.chipLabels.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(previa.chipLabels.enumerated()), id: \.offset) { i, texto in
                            let elegida = i == previa.selectedIndex
                            Button { nav.selectRoute(i) } label: {
                                Text(verbatim: texto).font(.subheadline.weight(.semibold))
                                    .foregroundStyle(elegida ? Theme.onAccent : Theme.text)
                                    .padding(.horizontal, 14).frame(minHeight: 44)
                                    .background(elegida ? Theme.live : Theme.surfaceHigh, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(elegida ? .isSelected : [])
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Button("Cancelar") { nav.cancelPreview() }.buttonStyle(TonalButtonStyle())
                Button { nav.go() } label: { Label("Ir", systemImage: "location.north.fill") }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.live))
            }
        }
    }
}

struct TarjetaNavegando: View {
    @Environment(AppModel.self) private var modelo
    let foto: NavSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let giro = foto.cue {
                HStack(spacing: 14) {
                    Image(systemName: NavigateIcons.maneuver(giro.dir)).font(.system(size: 34, weight: .bold))
                        .foregroundStyle(Theme.brand).frame(width: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: giro.distanceText).font(.title2.weight(.bold).monospacedDigit())
                        Text(verbatim: giro.text).font(.subheadline).foregroundStyle(Theme.textSecondary).lineLimit(2)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            HStack {
                dato("Tiempo", foto.metrics.time)
                dato("Llegada", foto.metrics.arrive)
                dato("Faltan", foto.metrics.left)
                Button("Terminar") { modelo.navigation.endNavigation() }
                    .buttonStyle(TonalButtonStyle()).frame(maxWidth: 100)
            }
            if foto.metrics.statusWarning {
                Text(verbatim: foto.metrics.status).font(.footnote).foregroundStyle(NavigateColors.warning)
            }
        }
    }

    private func dato(_ nombre: String, _ valor: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: nombre).font(.caption).foregroundStyle(Theme.textSecondary)
            Text(verbatim: valor).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct TarjetaLlegada: View {
    @Environment(AppModel.self) private var modelo
    let llegada: ArrivalCard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: llegada.title).font(.title3.weight(.bold))
            if !llegada.meta.isEmpty { Text(verbatim: llegada.meta).foregroundStyle(Theme.textSecondary) }
            HStack(spacing: 10) {
                Button("Guardar parqueo") { modelo.navigation.arrivalParkHere() }.buttonStyle(TonalButtonStyle())
                Button("Listo") { modelo.navigation.dismissArrival() }.buttonStyle(TonalButtonStyle())
            }
        }
    }
}

struct TarjetaGpx: View {
    @Environment(AppModel.self) private var modelo
    let gpx: GpxPreview

    var body: some View {
        let nav = modelo.navigation
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: gpx.name).font(.title3.weight(.bold)).lineLimit(2)
            Text(verbatim: [nav.summary(of: gpx), nav.pendingGpxReplaces].compactMap { $0 }.joined(separator: "\n"))
                .font(.subheadline).foregroundStyle(Theme.textSecondary)
            HStack(spacing: 10) {
                Button("Cancelar") { nav.cancelPendingGpx() }.buttonStyle(TonalButtonStyle())
                Button("Seguir este recorrido") { nav.followPendingGpx() }
                    .buttonStyle(PrimaryButtonStyle(tint: Theme.live))
            }
        }
    }
}
