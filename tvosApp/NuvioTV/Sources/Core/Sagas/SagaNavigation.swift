import Foundation

/// Abre el mapa de una saga desde donde sea (la portada «Saga - X» de una ficha): la pantalla raíz lo escucha
/// y deja la ficha detrás, para volver a ella con Menú/B.
enum SagaNavigation {
    static let openNotification = Notification.Name("nuvio.sagas.open")

    static func open(_ request: SagaMapRequest) {
        NotificationCenter.default.post(name: openNotification, object: request)
    }
}
