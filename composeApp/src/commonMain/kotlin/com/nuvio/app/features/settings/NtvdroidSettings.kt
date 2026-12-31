package com.nuvio.app.features.settings

import com.nuvio.app.features.sagas.SagaStorage
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Ajustes propios de NTVDroid que no son de las sagas. */
object NtvdroidSettings {
    private const val HIDE_DOWNLOADS = "ocultar_descargas"

    private val _hideDownloads = MutableStateFlow(SagaStorage.load(HIDE_DOWNLOADS) == "1")
    /** Oculta Descargas en Ajustes y la opción «Descargar» de las fuentes. */
    val hideDownloads: StateFlow<Boolean> = _hideDownloads.asStateFlow()

    fun setHideDownloads(value: Boolean) {
        _hideDownloads.value = value
        SagaStorage.save(HIDE_DOWNLOADS, if (value) "1" else "0")
    }
}
