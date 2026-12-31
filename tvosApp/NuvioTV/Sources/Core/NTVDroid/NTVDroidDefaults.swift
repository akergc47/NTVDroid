import Foundation

/// Lo que NTVDroid trae de inicio: la app en español latino y los tráilers encendidos, con sonido
/// y en el idioma de la app. Solo llena lo que nadie ha elegido; lo que el usuario cambie después
/// (o lo que traiga su cuenta de Nuvio) se respeta.
enum NTVDroidDefaults {
    static let latinoTag = AppLanguage.spanishLatinAmerica.tag
    /// Cada perfil recibe los valores de NTVDroid una sola vez.
    private static let appliedKey = "ntvdroid.defaults.v1"

    /// Antes de cargar el idioma: la pantalla de inicio de sesión ya sale en latino.
    static func applyToStandard() {
        let standard = UserDefaults.standard
        if standard.object(forKey: SettingsKey.language) == nil {
            standard.set(latinoTag, forKey: SettingsKey.language)
        }
    }

    /// Al activar un perfil, antes de las migraciones de sonido de NuvioTVOS.
    static func apply(to store: UserDefaults) {
        // Solo si nunca se eligió: «Sistema» guardado a propósito se respeta.
        if store.object(forKey: SettingsKey.language) == nil {
            store.set(latinoTag, forKey: SettingsKey.language)
        }
        guard !store.bool(forKey: appliedKey) else { return }
        store.set(true, forKey: appliedKey)

        // Datos de TMDB (títulos, sinopsis y tráilers) en el idioma de la app.
        if store.object(forKey: SettingsKey.tmdbEnabled) == nil {
            store.set(true, forKey: SettingsKey.tmdbEnabled)
        }
        // Tráilers: encendidos, también de fondo en la ficha, con sonido y en el idioma de la app.
        store.set(true, forKey: SettingsKey.trailersEnabled)
        store.set(true, forKey: SettingsKey.backgroundTrailersEnabled)
        store.set(true, forKey: SettingsKey.trailerSound)
        ProfileSettings.markTrailerSoundExplicit(in: store)
        let trailerLanguage = store.string(forKey: SettingsKey.trailerLanguage)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trailerLanguage.isEmpty
            || trailerLanguage.caseInsensitiveCompare(TrailerLanguagePreference.autoValue) == .orderedSame {
            store.set(TrailerLanguagePreference.followAppValue, forKey: SettingsKey.trailerLanguage)
        }
    }

    // MARK: - Ocultar funciones

    /// Ver juntos se oculta en la barra y en la ficha.
    static var isWatchPartyHidden: Bool { !TVTab.isWatchPartyEnabled }
    /// Descargas se oculta en la barra, en el reproductor y en el menú de cada fuente.
    static var isDownloadsHidden: Bool { !TVTab.isDownloadsShown }
}
