// SPDX-License-Identifier: AGPL-3.0-or-later
// Pantalla única: el mapa, el buscador arriba y abajo una tarjeta con lo que toca hacer ahora
// (conectar, elegir ruta, seguir la ruta o llegada).

import SwiftUI
import MapKit
import UniformTypeIdentifiers
import OpenCfMotoCore
import OpenCfMotoAppModel

/// Hojas que abre la pantalla principal.
enum Hoja: String, Identifiable {
    case vincular, moto, tablero
    var id: String { rawValue }
}

struct PantallaPrincipal: View {
    @Environment(AppModel.self) private var modelo
    @State private var camara: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var hoja: Hoja?
    @State private var conectarAlCerrar = false
    @State private var eligiendoGpx = false
    @State private var gpsPedido = false
    @Environment(\.scenePhase) private var fase
    @FocusState private var escribiendo: Bool

    var body: some View {
        let nav = modelo.navigation
        MapaRuta(foto: nav.snapshot, resultados: nav.results, guardados: [nav.home, nav.parked].compactMap { $0 },
                 gpx: nav.pendingGpx, camara: $camara)
            .safeAreaInset(edge: .top, spacing: 0) { arriba }
            .safeAreaInset(edge: .bottom, spacing: 0) { abajo }
            // GPS mientras el mapa está a la vista: sin posición no hay ruta que calcular.
            .onChange(of: fase != .background, initial: true) { _, visible in pedirGps(visible) }
            .onDisappear { pedirGps(false) }
            .onChange(of: NavigatePreviewFraming(nav.snapshot.preview)) { _, _ in encuadrar() }
            .onChange(of: nav.pendingGpx?.id) { _, _ in encuadrar() }
            .onChange(of: nav.snapshot.mode.isNavigating) { _, navegando in
                if navegando { seguir() }
            }
            .onChange(of: nav.typeOnPhoneRequested, initial: true) { _, pedido in
                // El tablero pidió escribir la búsqueda en el teléfono.
                guard pedido, !modelo.ride.isRideModeActive else { return }
                hoja = nil
                escribiendo = true
                nav.acknowledgeTypeOnPhone()
            }
            .onChange(of: modelo.connection.issue, initial: true) { _, problema in
                guard problema == .noBikePaired else { return }
                modelo.connection.dismissIssue()
                conectarAlCerrar = true
                hoja = .vincular
            }
            .sheet(item: $hoja, onDismiss: alCerrarHoja) { cual in
                switch cual {
                case .vincular: HojaVincular { conectarAlCerrar = true }
                case .moto: HojaMoto()
                case .tablero: HojaTablero()
                }
            }
            .fileImporter(isPresented: $eligiendoGpx, allowedContentTypes: Self.tiposGpx) { resultado in
                if case .success(let url) = resultado { modelo.handleOpenURL(url) }
            }
    }

    private static let tiposGpx: [UTType] = [UTType(filenameExtension: "gpx") ?? .xml, .xml]

    // MARK: - Arriba: estado y buscador

    private var arriba: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button { hoja = .moto } label: {
                    HStack(spacing: 8) {
                        Circle().fill(Textos.color(modelo.connection)).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: modelo.garage.selected?.name ?? "Mi moto").font(.subheadline.weight(.semibold))
                            Text(verbatim: Textos.estado(modelo.connection)).font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "gearshape.fill").foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                }
                .accessibilityLabel(Text("Moto y ajustes. \(Textos.estado(modelo.connection))"))
                botonCuadrado("rectangle.inset.filled.on.rectangle", "Ver el tablero") { hoja = .tablero }
                botonCuadrado("location.fill", "Centrar en mi posición") { seguir() }
            }
            .buttonStyle(.plain)

            buscador
            if mostrarResultados { listaResultados }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private func botonCuadrado(_ icono: String, _ nombre: String, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Image(systemName: icono)
                .frame(width: 48, height: 48)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
        .accessibilityLabel(Text(verbatim: nombre))
    }

    private var buscador: some View {
        @Bindable var nav = modelo.navigation
        return HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
            TextField("¿A dónde vamos?", text: $nav.query)
                .textFieldStyle(.plain)
                .focused($escribiendo)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { modelo.navigation.searchNow() }
            if nav.isSearching { ProgressView().controlSize(.small) }
            if !nav.query.isEmpty || !nav.results.isEmpty {
                Button {
                    modelo.navigation.clearSearch()
                    escribiendo = false
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textSecondary)
                        .frame(width: 32, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Borrar búsqueda"))
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(minHeight: 48)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Resultados

    /// Con el campo vacío y activo se ofrecen los lugares guardados y recientes.
    private var lugares: [Place] {
        let nav = modelo.navigation
        if !nav.results.isEmpty { return Textos.ordenar(nav.results, para: nav.query) }
        guard escribiendo, nav.query.isEmpty else { return [] }
        var vistos: [Place] = []
        for lugar in nav.favorites + nav.history
        where !(lugar.lat == 0 && lugar.lon == 0) && !vistos.contains(where: { $0.isSameLocation(as: lugar) }) {
            vistos.append(lugar)
        }
        return Array(vistos.prefix(8))
    }

    private var mostrarResultados: Bool {
        modelo.navigation.snapshot.preview == nil && !lugares.isEmpty
    }

    private var listaResultados: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(lugares, id: \.self) { lugar in
                    Button {
                        escribiendo = false
                        modelo.navigation.preview(lugar)
                        modelo.navigation.clearSearch()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: NavigateIcons.place(lugar.category)).frame(width: 24)
                                .foregroundStyle(Theme.brand)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: lugar.name).font(.body.weight(.medium))
                                if !lugar.subtitle.isEmpty {
                                    Text(verbatim: lugar.subtitle).font(.caption).foregroundStyle(Theme.textSecondary)
                                }
                            }
                            .lineLimit(1)
                            Spacer(minLength: 0)
                            if let metros = NavigateGeometry.distance(from: modelo.navigation.snapshot.puck
                                                                      ?? modelo.ride.lastFix?.point, to: lugar) {
                                Text(verbatim: NavigateGeometry.distanceText(metros, units: modelo.settings.current.map.units))
                                    .font(.caption.monospacedDigit()).foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 54)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Theme.outline)
                }
            }
        }
        .frame(maxHeight: min(CGFloat(lugares.count) * 55, 290))
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Abajo: la tarjeta del momento

    private var abajo: some View {
        let nav = modelo.navigation
        return VStack(alignment: .leading, spacing: 12) {
            if let aviso = modelo.banner ?? nav.lastError ?? nav.toast, !aviso.isEmpty {
                Button {
                    modelo.dismissBanner()
                    nav.dismissError()
                } label: {
                    Label { Text(verbatim: aviso) } icon: { Image(systemName: "info.circle.fill") }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(nav.lastError == nil ? Theme.textSecondary : NavigateColors.warning)
                }
                .buttonStyle(.plain)
            }
            if let gpx = nav.pendingGpx {
                TarjetaGpx(gpx: gpx)
            } else if let previa = nav.snapshot.preview {
                TarjetaRutas(previa: previa)
            } else if let llegada = nav.snapshot.arrival {
                TarjetaLlegada(llegada: llegada)
            } else if nav.snapshot.mode.isNavigating {
                TarjetaNavegando(foto: nav.snapshot)
            } else {
                accesosRapidos
            }
            BotonConexion()
        }
        .foregroundStyle(Theme.text)
        .cardStyle()
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var accesosRapidos: some View {
        let nav = modelo.navigation
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let casa = nav.home { ficha("Casa", "house.fill") { nav.preview(casa) } }
                if let moto = nav.parked { ficha("Mi parqueo", "parkingsign") { nav.preview(moto) } }
                ForEach(nav.poiChips, id: \.label) { chip in
                    ficha(Textos.categoria(chip.label), NavigateIcons.chip(chip)) { nav.searchNearby(chip) }
                }
                ficha("Abrir GPX", "point.topleft.down.to.point.bottomright.curvepath") { eligiendoGpx = true }
            }
        }
    }

    private func ficha(_ texto: String, _ icono: String, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Label(texto, systemImage: icono)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Theme.surfaceHigh, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Cámara y hojas

    /// `startLocationPreview` cuenta las peticiones: una por pantalla, nunca dos.
    private func pedirGps(_ si: Bool) {
        guard si != gpsPedido else { return }
        gpsPedido = si
        if si { modelo.ride.startLocationPreview() } else { modelo.ride.stopLocationPreview() }
    }

    private func seguir() {
        withAnimation { camara = .userLocation(followsHeading: true, fallback: .automatic) }
    }

    private func encuadrar() {
        let nav = modelo.navigation
        let yo = nav.snapshot.puck ?? modelo.ride.lastFix?.point
        // El mapa ya descuenta las tarjetas (safeAreaInset): basta un margen inferior normal.
        let zona: MKMapRect?
        if let gpx = nav.pendingGpx {
            zona = NavigateGeometry.framingRect(NavigateGeometry.coordinates(gpx.outline, maxPoints: 300), bottomPadding: 0.18)
        } else if let previa = nav.snapshot.preview {
            var puntos = [NavigateGeometry.coordinate(previa.place)]
            if let yo { puntos.append(NavigateGeometry.coordinate(yo)) }
            for ruta in previa.routes { puntos += NavigateGeometry.coordinates(ruta.points, maxPoints: 300) }
            zona = NavigateGeometry.framingRect(puntos, bottomPadding: 0.18)
        } else {
            zona = nil
        }
        if let zona { withAnimation { camara = .rect(zona) } }
    }

    private func alCerrarHoja() {
        guard conectarAlCerrar else { return }
        conectarAlCerrar = false
        if modelo.garage.selected != nil, !modelo.connection.phase.showsStop { modelo.connection.connect() }
    }
}
