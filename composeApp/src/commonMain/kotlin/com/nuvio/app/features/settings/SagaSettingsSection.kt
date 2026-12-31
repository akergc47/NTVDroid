package com.nuvio.app.features.settings

import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.nuvio.app.features.sagas.SagaCatalog

/** Ajustes › Inicio › Sagas (NTVDroid): lo que se puede cambiar de los mapas de sagas. */
@Composable
internal fun SagaSettingsSection(isTablet: Boolean) {
    val s by SagaCatalog.settings.collectAsStateWithLifecycle()
    var confirmReset by remember { mutableStateOf(false) }
    var confirmClear by remember { mutableStateOf(false) }
    SettingsSection(title = "Sagas", isTablet = isTablet) {
        SettingsGroup(isTablet = isTablet) {
            SettingsSwitchRow(
                title = "Fila Sagas en el Inicio",
                description = "Las sagas como catálogo, después de Continuar viendo",
                checked = s.homeRow, isTablet = isTablet,
                onCheckedChange = { v -> SagaCatalog.updateSettings { it.copy(homeRow = v) } },
            )
            SettingsGroupDivider(isTablet = isTablet)
            SettingsSwitchRow(
                title = "Sagas en Buscar",
                description = "Una portada «Saga - X» entre los resultados cuando lo buscado es una saga o uno de sus títulos",
                checked = s.search, isTablet = isTablet,
                onCheckedChange = { v -> SagaCatalog.updateSettings { it.copy(search = v) } },
            )
            SettingsGroupDivider(isTablet = isTablet)
            SettingsSwitchRow(
                title = "Portada de saga en la ficha",
                description = "La portada «Saga - X» al final de la ficha de cada película o serie con saga",
                checked = s.details, isTablet = isTablet,
                onCheckedChange = { v -> SagaCatalog.updateSettings { it.copy(details = v) } },
            )
            SettingsGroupDivider(isTablet = isTablet)
            SettingsSwitchRow(
                title = "Más sagas de TMDB",
                description = "Arma más sagas de películas con las colecciones de TMDB. Usa la clave de TMDB de tu cuenta",
                checked = s.tmdb, isTablet = isTablet,
                onCheckedChange = { v -> SagaCatalog.updateSettings { it.copy(tmdb = v) } },
            )
            SettingsGroupDivider(isTablet = isTablet)
            SettingsSwitchRow(
                title = "Candado en lo que falta",
                description = "Las paradas a las que aún no llegas se ven en gris con candado (se abren igual)",
                checked = s.lockedStops, isTablet = isTablet,
                onCheckedChange = { v -> SagaCatalog.updateSettings { it.copy(lockedStops = v) } },
            )
            SettingsGroupDivider(isTablet = isTablet)
            SettingsNavigationRow(
                title = "Empezar las sagas de nuevo",
                description = "Todo en blanco desde hoy en este perfil; lo que veas después se va marcando",
                isTablet = isTablet,
                onClick = { confirmReset = true },
            )
            SettingsGroupDivider(isTablet = isTablet)
            SettingsNavigationRow(
                title = "Borrar lo guardado de las sagas",
                description = "Las colecciones de TMDB, los episodios y las fotos ya leídos; se vuelven a pedir",
                isTablet = isTablet,
                onClick = { confirmClear = true },
            )
        }
    }
    if (confirmReset) AlertDialog(
        onDismissRequest = { confirmReset = false },
        title = { Text("¿Empezar las sagas de nuevo?") },
        text = { Text("El progreso de todas las sagas de este perfil queda en blanco. Tu historial de Nuvio no cambia.") },
        confirmButton = { TextButton(onClick = { confirmReset = false; SagaCatalog.resetProgress() }) { Text("Empezar de nuevo") } },
        dismissButton = { TextButton(onClick = { confirmReset = false }) { Text("Cancelar") } },
    )
    if (confirmClear) AlertDialog(
        onDismissRequest = { confirmClear = false },
        title = { Text("¿Borrar lo guardado de las sagas?") },
        confirmButton = { TextButton(onClick = { confirmClear = false; SagaCatalog.clearCaches() }) { Text("Borrar") } },
        dismissButton = { TextButton(onClick = { confirmClear = false }) { Text("Cancelar") } },
    )
}
