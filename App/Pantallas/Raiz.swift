// SPDX-License-Identifier: AGPL-3.0-or-later
// Raíz: bienvenida la primera vez, y los avisos que aplican a toda la app.

import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif
import OpenCfMotoCore
import OpenCfMotoAppModel

struct Raiz: View {
    @Environment(AppModel.self) private var modelo

    var body: some View {
        Group {
            if modelo.permissions.hasCompletedOnboarding {
                PantallaPrincipal()
            } else {
                Bienvenida()
            }
        }
        .modifier(AlertaConexion(activa: modelo.connection.manualJoin == nil && !modelo.ride.isRideModeActive))
        .alert("¿Importar este archivo?", isPresented: Binding(
            get: { modelo.pendingImport != nil }, set: { _ in }), presenting: modelo.pendingImport) { _ in
            Button("Importar") { modelo.confirmPendingImport() }
            Button("Cancelar", role: .cancel) { modelo.cancelPendingImport() }
        } message: { archivo in
            Text("«\(archivo.fileName)» reemplazará los ajustes o lugares actuales.")
        }
        .sheet(item: Binding(
            get: { modelo.connection.manualJoin },
            set: { if $0 == nil, modelo.connection.manualJoin != nil { modelo.connection.cancelManualJoin() } }
        )) { HojaWifi(datos: $0).modifier(AlertaConexion(activa: true)) }
        #if os(iOS)
        .fullScreenCover(isPresented: Binding(
            get: { modelo.ride.isRideModeActive },
            set: { if !$0, modelo.ride.isRideModeActive { modelo.ride.exitRideMode() } }
        )) { ModoBolsillo().statusBarHidden(true).persistentSystemOverlays(.hidden) }
        #endif
    }
}

/// Problemas de conexión. `.noBikePaired` no es alerta: abre el escáner.
struct AlertaConexion: ViewModifier {
    @Environment(AppModel.self) private var modelo
    let activa: Bool

    func body(content: Content) -> some View {
        let problema = activa && modelo.connection.issue != .noBikePaired ? modelo.connection.issue : nil
        content.alert(problema.map(Textos.titulo) ?? "", isPresented: Binding(get: { problema != nil }, set: { _ in }),
                      presenting: problema) { cual in
            if cual == .localNetworkDenied {
                Button("Abrir Ajustes") {
                    modelo.connection.dismissIssue()
                    modelo.permissions.openAppSettings()
                }
            } else {
                Button("Reintentar") {
                    modelo.connection.dismissIssue()
                    modelo.connection.connect()
                }
            }
            Button("Cerrar", role: .cancel) { modelo.connection.dismissIssue() }
        } message: { Text(verbatim: Textos.detalle($0)) }
    }
}

struct Bienvenida: View {
    @Environment(AppModel.self) private var modelo
    @State private var pidiendo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Spacer()
            Text("Tu ruta, en el tablero").font(.largeTitle.weight(.bold))
            Text("Eliges el destino en el iPhone y la moto muestra el mapa y los giros.")
                .font(.title3).foregroundStyle(Theme.textSecondary)
            VStack(alignment: .leading, spacing: 18) {
                fila("location.fill", "Ubicación", "Para guiarte y mover el mapa.")
                fila("wifi", "Red local", "Para hablar con el tablero por su Wi-Fi.")
                fila("antenna.radiowaves.left.and.right", "Datos móviles",
                     "El Wi-Fi de la moto no tiene internet: mapas y rutas usan tu plan.")
            }
            Text("Elige la ruta antes de arrancar.").font(.footnote).foregroundStyle(Theme.textSecondary)
            Spacer()
            Button {
                pidiendo = true
                modelo.permissions.requestLocation()
                Task {
                    await modelo.permissions.requestLocalNetwork()
                    modelo.permissions.completeOnboarding()
                }
            } label: {
                if pidiendo { ProgressView() } else { Text("Empezar") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(pidiendo)
        }
        .foregroundStyle(Theme.text)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.background.ignoresSafeArea())
    }

    private func fila(_ icono: String, _ titulo: String, _ texto: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icono).font(.title3).foregroundStyle(Theme.brand).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: titulo).font(.headline)
                Text(verbatim: texto).font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Con cuenta gratuita de Apple la app no puede unirse sola al Wi-Fi: muestra los datos y espera.
struct HojaWifi: View {
    @Environment(AppModel.self) private var modelo
    let datos: ManualWifiJoinPrompt
    @State private var copiada = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Red") { Text(verbatim: datos.ssid).textSelection(.enabled) }
                    if let clave = datos.password, !clave.isEmpty {
                        LabeledContent("Contraseña") { Text(verbatim: clave).monospaced().textSelection(.enabled) }
                        Button { copiar(clave) } label: {
                            Label(copiada ? "Copiada (dura 2 minutos)" : "Copiar contraseña",
                                  systemImage: copiada ? "checkmark" : "doc.on.doc")
                        }
                    }
                } footer: {
                    Text("Abre Ajustes ▸ Wi-Fi, elige esa red y vuelve aquí. Si iOS avisa que no hay internet, elige seguir usándola.")
                }
                Button("Ya estoy conectado") { modelo.connection.confirmManualJoin() }
            }
            .formStyle(.grouped)
            .tituloEnLinea("Únete al Wi-Fi de la moto")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { modelo.connection.cancelManualJoin() } }
            }
        }
    }

    private func copiar(_ clave: String) {
        #if os(iOS)
        // No se comparte con otros dispositivos y se borra sola.
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: clave]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
        #endif
        copiada = true
    }
}

/// Pantalla negra que mantiene la app en primer plano (iOS corta el vídeo si se bloquea el teléfono).
struct ModoBolsillo: View {
    @Environment(AppModel.self) private var modelo

    var body: some View {
        VStack(spacing: 24) {
            HStack(spacing: 8) {
                Circle().fill(Textos.color(modelo.connection)).frame(width: 10, height: 10)
                Text(verbatim: Textos.estado(modelo.connection)).font(.headline)
            }
            Spacer()
            Text(verbatim: modelo.ride.speedText.isEmpty ? modelo.ride.gpsStatus : modelo.ride.speedText)
                .font(.system(size: 72, weight: .bold, design: .rounded)).minimumScaleFactor(0.3).lineLimit(1)
            if let giro = modelo.navigation.snapshot.cue {
                Label { Text(verbatim: giro.distanceText) } icon: { Image(systemName: NavigateIcons.maneuver(giro.dir)) }
                    .font(.largeTitle.weight(.bold))
                Text(verbatim: giro.text).font(.title3).multilineTextAlignment(.center)
            }
            Spacer()
            Text("No bloquees el iPhone: el mapa del tablero se pausaría.\nMantén pulsado para salir.")
                .font(.footnote).multilineTextAlignment(.center)
        }
        .foregroundStyle(.white.opacity(0.6))
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 1.5) { modelo.ride.exitRideMode() }
        .accessibilityAction(named: Text("Salir del modo bolsillo")) { modelo.ride.exitRideMode() }
    }
}
