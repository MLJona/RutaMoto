// SPDX-License-Identifier: AGPL-3.0-or-later
// Cámara para el QR (solo iPhone): VisionKit y, si no está disponible, AVFoundation.

import SwiftUI
import AVFoundation
import VisionKit

struct CamaraQR: View {
    var activa: Bool
    var alLeer: (String) -> Void

    @Environment(\.scenePhase) private var fase
    @State private var permiso = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var zoomMaximo = 1.0
    @State private var ultimo: (texto: String, hora: Date)?

    var body: some View {
        ZStack {
            Color.black
            if permiso == .authorized {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    QRDataScannerView(zoom: 1, maxZoom: $zoomMaximo, isActive: activa && fase == .active, onCode: leido)
                } else if AVCaptureDevice.default(for: .video) != nil {
                    QRCaptureSessionView(zoom: 1, maxZoom: $zoomMaximo, isActive: activa && fase == .active, onCode: leido)
                } else {
                    mensaje("Este dispositivo no tiene cámara. Usa una foto del QR o los datos del Wi-Fi.")
                }
            } else if permiso == .notDetermined {
                ProgressView()
            } else {
                mensaje("Permite la cámara en Ajustes ▸ RutaMoto, o usa una foto del QR.")
            }
        }
        .clipped()
        .task {
            if permiso == .notDetermined { _ = await AVCaptureDevice.requestAccess(for: .video) }
            permiso = AVCaptureDevice.authorizationStatus(for: .video)
        }
        .onChange(of: fase) { _, nueva in
            if nueva == .active { permiso = AVCaptureDevice.authorizationStatus(for: .video) }
        }
    }

    /// La cámara repite el mismo código muchas veces por segundo.
    private func leido(_ texto: String) {
        if let ultimo, ultimo.texto == texto, Date().timeIntervalSince(ultimo.hora) < 3 { return }
        ultimo = (texto, Date())
        alLeer(texto)
    }

    private func mensaje(_ texto: String) -> some View {
        Text(verbatim: texto).font(.subheadline).foregroundStyle(.white).multilineTextAlignment(.center).padding(24)
    }
}
