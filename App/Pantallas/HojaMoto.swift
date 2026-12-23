// SPDX-License-Identifier: AGPL-3.0-or-later
// Motos vinculadas y los ajustes que de verdad hacen falta.

import SwiftUI
import OpenCfMotoCore
import OpenCfMotoAppModel

struct HojaMoto: View {
    @Environment(AppModel.self) private var modelo
    @Environment(\.dismiss) private var cerrar
    @State private var vinculando = false
    @State private var porBorrar: GarageBike?
    @State private var registro: URL?

    var body: some View {
        NavigationStack {
            Form {
                Section("Motos") {
                    ForEach(modelo.garage.bikes) { moto in
                        HStack {
                            Button { modelo.garage.select(moto.id) } label: {
                                HStack {
                                    Image(systemName: moto.id == modelo.garage.selected?.id ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(Theme.brand)
                                    VStack(alignment: .leading) {
                                        Text(verbatim: moto.name)
                                        Text(verbatim: moto.ssid).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            Button(role: .destructive) { porBorrar = moto } label: { Image(systemName: "trash") }
                                .accessibilityLabel(Text("Eliminar \(moto.name)"))
                        }
                        .buttonStyle(.borderless)
                    }
                    Button { vinculando = true } label: { Label("Vincular una moto", systemImage: "qrcode.viewfinder") }
                }

                Section("Ruta") {
                    interruptor("Indicaciones por voz", \.voiceOn)
                    interruptor("Evitar peajes", \.avoidTolls)
                    interruptor("Evitar autopistas", \.avoidHighways)
                    Picker("Mapa del tablero", selection: mapa(\.theme)) {
                        Text("Automático").tag(MapTheme.auto)
                        Text("Día").tag(MapTheme.day)
                        Text("Noche").tag(MapTheme.night)
                    }
                }

                Section {
                    Toggle("Conectar al abrir la app", isOn: Binding(
                        get: { modelo.settings.current.autoConnect }, set: { modelo.settings.setAutoConnect($0) }))
                    Toggle("Botones del manillar", isOn: Binding(
                        get: { modelo.controls.isRemoteEnabled }, set: { modelo.controls.setRemoteEnabled($0) }))
                    Picker("Calidad de imagen", selection: Binding(
                        get: { modelo.settings.current.videoQuality }, set: { modelo.settings.setVideoQuality($0) })) {
                        Text("Fluida").tag(VideoQuality.smooth)
                        Text("Equilibrada").tag(VideoQuality.balanced)
                        Text("Nítida").tag(VideoQuality.sharp)
                    }
                    Toggle("Identificarse como Android", isOn: Binding(
                        get: { modelo.settings.identifyAsAndroidPhone }, set: { modelo.settings.setIdentifyAsAndroidPhone($0) }))
                } header: {
                    Text("Conexión")
                } footer: {
                    Text("Con los botones del manillar, presiona uno y los controles aparecen unos segundos en el tablero. Pausan la música de otras apps mientras están activos. Prueba «Identificarse como Android» solo si el tablero rechaza la conexión.")
                }

                Section("Si algo falla") {
                    if let registro {
                        ShareLink(item: registro) { Label("Compartir registro", systemImage: "square.and.arrow.up") }
                    } else {
                        Button { registro = try? modelo.logs.exportLogs().url } label: {
                            Label("Preparar registro", systemImage: "doc.text")
                        }
                    }
                    Button { modelo.permissions.openAppSettings() } label: { Label("Permisos de la app", systemImage: "gear") }
                }

                Section {
                    Text("RutaMoto \(modelo.appVersion). Basada en OpenCfMoto (AGPL-3.0). Mapa © colaboradores de OpenStreetMap. Sin afiliación con CFMOTO, Carbit ni Apple.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .tituloEnLinea("Moto y ajustes")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } } }
            .sheet(isPresented: $vinculando) { HojaVincular {} }
            .confirmationDialog("¿Eliminar esta moto?", isPresented: Binding(
                get: { porBorrar != nil }, set: { if !$0 { porBorrar = nil } }), presenting: porBorrar) { moto in
                Button("Eliminar \(moto.name)", role: .destructive) { modelo.garage.remove(moto.id) }
            } message: { _ in
                Text("Tendrás que escanear el QR otra vez para conectarte.")
            }
        }
    }

    private func mapa<V>(_ campo: WritableKeyPath<MapPreferences, V>) -> Binding<V> {
        Binding(get: { modelo.settings.current.map[keyPath: campo] }, set: { valor in
            var mapa = modelo.settings.current.map
            mapa[keyPath: campo] = valor
            modelo.settings.setMapPreferences(mapa)
        })
    }

    private func interruptor(_ nombre: String, _ campo: WritableKeyPath<MapPreferences, Bool>) -> some View {
        Toggle(nombre, isOn: mapa(campo))
    }
}
