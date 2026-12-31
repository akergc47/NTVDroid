package com.nuvio.app.features.sagas

/** Lo que se guarda de las sagas: un texto por clave. */
expect object SagaStorage {
    fun load(key: String): String?
    fun save(key: String, value: String)
    fun remove(key: String)
}
