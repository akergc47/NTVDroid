import SwiftUI

/// Ajustes › Inicio › Ocultar funciones: quitar Ver juntos y Descargas de toda la app.
/// Usa las mismas opciones que Diseño › Barra lateral, así que ambas pantallas siempre coinciden.
struct NTVDroidHideGroup: View {
    let accentColor: Color

    @AppStorage(SettingsKey.showWatchPartyTab) private var showWatchParty = true
    @AppStorage(SettingsKey.showDownloadsTab) private var showDownloads = true
    @AppStorage(SettingsKey.playerShowDownloads) private var playerShowDownloads = true

    init(accentColor: Color) { self.accentColor = accentColor }

    var body: some View {
        SettingsGroup(
            title: "Ocultar funciones",
            subtitle: "Quita de la app lo que no usas. Puedes volver a mostrarlo cuando quieras"
        ) {
            if WatchPartyConfiguration.isEnabled {
                SettingsToggleRow(
                    title: "Ocultar Ver juntos",
                    subtitle: "Sin Ver juntos en la barra ni el botón Ver juntos en la ficha",
                    isOn: Binding(
                        get: { !showWatchParty },
                        set: { hide in
                            showWatchParty = !hide
                        }
                    ),
                    accentColor: accentColor
                )
                .settingsLeaf(.home, section: "HOME LAYOUT")
            }
            SettingsToggleRow(
                title: "Ocultar Descargas",
                subtitle: "Sin Descargas en la barra, en el reproductor ni en el menú de cada fuente",
                isOn: Binding(
                    get: { !showDownloads },
                    set: { hide in
                        showDownloads = !hide
                        playerShowDownloads = !hide
                    }
                ),
                accentColor: accentColor
            )
            .settingsLeaf(.home, section: "HOME LAYOUT")
        }
    }
}
