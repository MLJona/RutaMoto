// SPDX-License-Identifier: AGPL-3.0-or-later
// Lo mismo que ve el tablero, dibujado en el teléfono. Funciona también sin moto. Los toques entran
// por la misma vía que los del tablero táctil. Adaptado de DashPreviewFeed / DashPreviewSurface.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoApple
import OpenCfMotoAppModel

/// `CGImage` es inmutable: se puede pasar entre hilos.
private struct Cuadro: @unchecked Sendable {
    let imagen: CGImage
}

struct HojaTablero: View {
    @Environment(AppModel.self) private var modelo
    @Environment(\.dismiss) private var cerrar
    @Environment(\.dibujanteTablero) private var dibujante
    @Environment(\.relojTablero) private var reloj
    @Environment(\.scenePhase) private var fase
    @State private var cuadro: Cuadro?
    @State private var tocando = false

    var body: some View {
        let lienzo = modelo.ride.canvasSize
        NavigationStack {
            VStack(spacing: 16) {
                GeometryReader { geo in
                    ZStack {
                        Color.black
                        if let cuadro {
                            Image(cuadro.imagen, scale: 1, label: Text("Imagen del tablero")).resizable()
                        } else {
                            ProgressView()
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(toque(geo.size, lienzo))
                }
                .aspectRatio(lienzo.width / max(lienzo.height, 1), contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.outline))

                Text(verbatim: modelo.connection.phase.isLive
                     ? "Esto es lo que se está enviando a la moto."
                     : "Así se verá en la moto cuando conectes.")
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .tituloEnLinea("Tablero")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Cerrar") { cerrar() } } }
        }
        .onAppear { modelo.ride.startLocationPreview() }
        .onDisappear { modelo.ride.stopLocationPreview() }
        .task(id: fase == .background) { if fase != .background { await dibujar() } }
    }

    private func dibujar() async {
        guard let dibujante else { return }
        let viaje = modelo.ride
        while !Task.isCancelled {
            let ahora = reloj()
            let nuevo = await Task.detached(priority: .userInitiated) { () -> Cuadro? in
                dibujante.makeImage(viaje.displayList(now: ahora), scale: 1).map(Cuadro.init)
            }.value
            if let nuevo { cuadro = nuevo }
            try? await Task.sleep(for: .milliseconds(120))
        }
    }

    private func toque(_ vista: CGSize, _ lienzo: DashSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { valor in
                enviar(tocando ? .move : .down, valor.location, vista, lienzo)
                tocando = true
            }
            .onEnded { valor in
                enviar(.up, valor.location, vista, lienzo)
                tocando = false
            }
    }

    private func enviar(_ accion: DashTouch.Action, _ punto: CGPoint, _ vista: CGSize, _ lienzo: DashSize) {
        guard vista.width > 0, vista.height > 0 else { return }
        let x = min(max(punto.x / vista.width, 0), 1) * lienzo.width
        let y = min(max(punto.y / vista.height, 0), 1) * lienzo.height
        modelo.ride.sendPreviewInput(.touch(DashTouch(action: accion, x: min(Int(x), Int(lienzo.width) - 1),
                                                      y: min(Int(y), Int(lienzo.height) - 1), time: reloj())))
    }
}

// MARK: - Inyección desde el arranque de la app

private struct ClaveDibujante: EnvironmentKey { static let defaultValue: DashRenderer? = nil }
private struct ClaveReloj: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
}

extension EnvironmentValues {
    var dibujanteTablero: DashRenderer? {
        get { self[ClaveDibujante.self] }
        set { self[ClaveDibujante.self] = newValue }
    }
    /// Segundos monotónicos del reloj del modelo.
    var relojTablero: @MainActor @Sendable () -> TimeInterval {
        get { self[ClaveReloj.self] }
        set { self[ClaveReloj.self] = newValue }
    }
}
