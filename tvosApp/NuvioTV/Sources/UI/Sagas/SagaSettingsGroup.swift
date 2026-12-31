import SwiftUI

/// Ajustes › Inicio › Sagas: lo que se puede cambiar de los mapas de sagas.
struct SagaSettingsGroup: View {
    let accentColor: Color

    @AppStorage(SagaSettings.homeRowKey, store: .standard) private var homeRow = true
    @AppStorage(SagaSettings.searchKey, store: .standard) private var search = true
    @AppStorage(SagaSettings.detailsKey, store: .standard) private var details = true
    @AppStorage(SagaSettings.tmdbKey, store: .standard) private var tmdb = true
    @AppStorage(SagaSettings.lockedStopsKey, store: .standard) private var lockedStops = true
    @AppStorage(SagaSettings.soundKey, store: .standard) private var sound = true
    @State private var confirmsReset = false
    @State private var confirmsClear = false

    init(accentColor: Color) { self.accentColor = accentColor }

    var body: some View {
        SettingsGroup(
            title: "Sagas",
            subtitle: "Mapas de sagas de películas y series, con tu progreso desde que empiezas a verlas"
        ) {
            SettingsToggleRow(
                title: "Fila Sagas en el Inicio",
                subtitle: "Las sagas como catálogo, después de Continuar viendo",
                isOn: binding($homeRow),
                accentColor: accentColor
            )
            .settingsLeaf(.home, section: "HOME LAYOUT")
            SettingsToggleRow(
                title: "Sagas en Buscar",
                subtitle: "Una portada «Saga - X» entre los resultados cuando lo buscado es una saga o uno de sus títulos",
                isOn: binding($search),
                accentColor: accentColor
            )
            .settingsLeaf(.home, section: "HOME LAYOUT")
            SettingsToggleRow(
                title: "Portada de saga en la ficha",
                subtitle: "La portada «Saga - X» al final de la ficha de cada película o serie con saga",
                isOn: binding($details),
                accentColor: accentColor
            )
            .settingsLeaf(.home, section: "HOME LAYOUT")
            SettingsToggleRow(
                title: "Más sagas de TMDB",
                subtitle: "Arma más sagas de películas con las colecciones de TMDB. Usa la clave de TMDB de tu cuenta",
                isOn: binding($tmdb),
                accentColor: accentColor
            )
            .settingsLeaf(.home, section: "HOME LAYOUT")
            SettingsToggleRow(
                title: "Candado en lo que falta",
                subtitle: "Las paradas a las que aún no llegas se ven en gris con candado (se abren igual)",
                isOn: binding($lockedStops),
                accentColor: accentColor
            )
            .settingsLeaf(.home, section: "HOME LAYOUT")
            SettingsToggleRow(
                title: "Sonido al moverte",
                subtitle: "Un clic al pasar por las películas y series del mapa de una saga",
                isOn: binding($sound),
                accentColor: accentColor
            )
            .settingsLeaf(.home, section: "HOME LAYOUT")
            SettingsActionRow(
                title: "Empezar las sagas de nuevo",
                subtitle: "Todo en blanco desde hoy en este perfil; lo que veas después se va marcando",
                value: "",
                accentColor: accentColor,
                action: { confirmsReset = true }
            )
            .settingsLeaf(.home, section: "HOME LAYOUT")
            SettingsActionRow(
                title: "Borrar lo guardado de las sagas",
                subtitle: "Las colecciones de TMDB, los episodios y las fotos ya leídos; se vuelven a pedir",
                value: "",
                accentColor: accentColor,
                action: { confirmsClear = true }
            )
            .settingsLeaf(.home, section: "HOME LAYOUT")
        }
        .settingsPlaces([SettingsPlace(.home, "HOME LAYOUT")])
        .alert("¿Empezar las sagas de nuevo?", isPresented: $confirmsReset) {
            Button("Empezar de nuevo", role: .destructive) { SagaCatalog.shared.resetProgress() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("El progreso de todas las sagas de este perfil queda en blanco. Tu historial de Nuvio no cambia.")
        }
        .alert("¿Borrar lo guardado de las sagas?", isPresented: $confirmsClear) {
            Button("Borrar", role: .destructive) { SagaCatalog.shared.clearCaches() }
            Button("Cancelar", role: .cancel) {}
        }
    }

    /// Cada cambio avisa a las filas, a Buscar y a las fichas.
    private func binding(_ value: Binding<Bool>) -> Binding<Bool> {
        Binding(
            get: { value.wrappedValue },
            set: { new in
                value.wrappedValue = new
                NotificationCenter.default.post(name: SagaSettings.changedNotification, object: nil)
            }
        )
    }
}
