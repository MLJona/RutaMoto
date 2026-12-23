// SPDX-License-Identifier: AGPL-3.0-or-later
// Vincular la moto: QR de MotoPlay con la cámara, desde una foto, o los datos del Wi-Fi a mano.

import SwiftUI
import PhotosUI
import CoreImage
import OpenCfMotoAppModel

struct HojaVincular: View {
    var alVincular: () -> Void

    @Environment(AppModel.self) private var modelo
    @Environment(\.dismiss) private var cerrar
    @State private var foto: PhotosPickerItem?
    @State private var aviso: String?
    @State private var red = ""
    @State private var clave = ""
    @State private var terminado = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    #if os(iOS)
                    CamaraQR(activa: !terminado) { vincular(modelo.garage.pair(rawQR: $0)) }
                        .frame(height: 300)
                        .listRowInsets(EdgeInsets())
                    #endif
                    PhotosPicker(selection: $foto, matching: .images) {
                        Label("Usar una foto del QR", systemImage: "photo")
                    }
                } header: {
                    Text("Escanea el QR del tablero")
                } footer: {
                    Text("En la moto abre MotoPlay o Conexión telefónica y apunta la cámara al código.")
                }
                if let aviso {
                    Label(aviso, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.error)
                }
                Section("O escribe los datos del Wi-Fi") {
                    TextField("Nombre de la red (CFMOTO-…)", text: $red).autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)  // el nombre distingue mayúsculas
                        #endif
                    SecureField("Contraseña", text: $clave)
                    Button("Vincular") {
                        vincular(modelo.garage.pairManually(ssid: red, password: clave, name: nil))
                    }
                    .disabled(red.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .formStyle(.grouped)
            .tituloEnLinea("Vincular moto")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } } }
            .onChange(of: foto) { _, nueva in
                guard let nueva else { return }
                foto = nil
                Task { await leer(nueva) }
            }
        }
    }

    private func vincular(_ resultado: PairingOutcome) {
        guard !terminado else { return }
        switch resultado {
        case .paired:
            terminado = true
            alVincular()
            cerrar()
        case .invalid(let motivo):
            aviso = motivo.isEmpty ? "Ese QR no es de MotoPlay." : motivo
        }
    }

    private func leer(_ item: PhotosPickerItem) async {
        guard let datos = try? await item.loadTransferable(type: Data.self), let texto = LectorQR.leer(datos) else {
            aviso = "No encontré un QR en esa foto. Prueba con una más nítida."
            return
        }
        vincular(modelo.garage.pair(rawQR: texto))
    }
}

enum LectorQR {
    static func leer(_ datos: Data) -> String? {
        guard let imagen = CIImage(data: datos, options: [.applyOrientationProperty: true]) else { return nil }
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let encontrados = detector?.features(in: imagen) ?? []
        return encontrados.lazy.compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first { !$0.isEmpty }
    }
}
