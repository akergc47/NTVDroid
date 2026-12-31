package com.nuvio.app.features.sagas

import com.nuvio.app.core.storage.AppleFileStringStorage

actual object SagaStorage {
    private fun k(key: String) = "sagas_$key"
    actual fun load(key: String): String? = AppleFileStringStorage.load(k(key))
    actual fun save(key: String, value: String) { AppleFileStringStorage.save(k(key), value) }
    actual fun remove(key: String) { AppleFileStringStorage.remove(k(key)) }
}
