package com.nuvio.app.features.sagas

/** El sonido (y la vibración suave) al moverse por las paradas de una saga. */
expect object SagaFeedback {
    /** Al pasar de una parada a otra mientras se desliza el mapa. */
    fun move()
    /** Al tocar una parada, una pestaña o un botón del mapa. */
    fun select()
}
