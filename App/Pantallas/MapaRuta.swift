// SPDX-License-Identifier: AGPL-3.0-or-later
// Mapa del teléfono. Adaptado de NavigateMapLayer.swift (OpenCfMoto para iOS): dibuja lo mismo
// que publica la sesión de navegación, que es también lo que ve el tablero.

import SwiftUI
import MapKit
import OpenCfMotoCore
import OpenCfMotoAppModel

struct MapaRuta: View {
    let foto: NavSnapshot
    let resultados: [Place]
    let guardados: [Place]
    let gpx: GpxPreview?
    @Binding var camara: MapCameraPosition

    var body: some View {
        Map(position: $camara) {
            UserAnnotation()

            if let ruta = foto.route, foto.preview == nil, ruta.points.count > 1 {
                linea(ruta.points, Theme.brand, 6)
            }

            if let previa = foto.preview {
                ForEach(NavigateGeometry.alternativeIndices(previa), id: \.self) { i in
                    linea(previa.routes[i].points, NavigateColors.alternative, 5)
                }
                if let elegida = previa.selectedRoute, elegida.points.count > 1 {
                    linea(elegida.points, Theme.live, 7)
                }
                marca(previa.place, Theme.brand)
            }

            if let gpx, gpx.outline.count > 1 {
                linea(gpx.outline, Theme.live, 6)
            }

            if foto.showStraightLineToDestination, let destino = foto.destination, let yo = foto.puck {
                MapPolyline(coordinates: [NavigateGeometry.coordinate(yo), NavigateGeometry.coordinate(destino)])
                    .stroke(NavigateColors.straightLine, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
            }

            if let destino = foto.destination, foto.preview == nil {
                Marker(destino.name, systemImage: "flag.checkered", coordinate: NavigateGeometry.coordinate(destino))
                    .tint(Theme.error)
            }

            ForEach(NavigateGeometry.pins(foto, extra: guardados), id: \.self) { marca($0, Theme.idle) }
            ForEach(resultados, id: \.self) { marca($0, Theme.busy) }

            if let yo = foto.puck, foto.mode.isNavigating {
                Annotation("Tu posición", coordinate: NavigateGeometry.coordinate(yo), anchor: .center) {
                    Image(systemName: "location.north.circle.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(Theme.brand, Theme.background)
                        .rotationEffect(.degrees(foto.puckBearingDeg))
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
    }

    private func linea(_ puntos: [TrackPoint], _ color: Color, _ ancho: CGFloat) -> some MapContent {
        MapPolyline(coordinates: NavigateGeometry.coordinates(puntos))
            .stroke(color, style: StrokeStyle(lineWidth: ancho, lineCap: .round, lineJoin: .round))
    }

    private func marca(_ lugar: Place, _ color: Color) -> some MapContent {
        Marker(lugar.name, systemImage: NavigateIcons.place(lugar.category),
               coordinate: NavigateGeometry.coordinate(lugar))
            .tint(color)
    }
}
