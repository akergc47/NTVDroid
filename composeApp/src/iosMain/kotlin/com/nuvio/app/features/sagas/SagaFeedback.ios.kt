package com.nuvio.app.features.sagas

import platform.AudioToolbox.AudioServicesPlaySystemSound
import platform.UIKit.UIImpactFeedbackGenerator
import platform.UIKit.UIImpactFeedbackStyle
import platform.UIKit.UISelectionFeedbackGenerator

actual object SagaFeedback {
    private val selection by lazy { UISelectionFeedbackGenerator() }
    private val impact by lazy { UIImpactFeedbackGenerator(UIImpactFeedbackStyle.UIImpactFeedbackStyleLight) }

    // Los clics del teclado del sistema (1104 y 1105): suenan con el volumen de los avisos y respetan el modo silencio.
    actual fun move() {
        AudioServicesPlaySystemSound(1104u)
        selection.selectionChanged()
    }

    actual fun select() {
        AudioServicesPlaySystemSound(1105u)
        impact.impactOccurred()
    }
}
