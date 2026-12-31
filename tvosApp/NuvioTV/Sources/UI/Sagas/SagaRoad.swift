import CoreGraphics
import Foundation

/*
 * Dónde va cada cosa en un mapa de saga. Todo en las unidades del diseño: una pantalla mide 1440 × 810 de
 * ellas, sea cual sea la tele. Las posiciones se calculan aquí en lugar de medirse, así solo se dibuja la
 * parte del camino que está en pantalla (como en Nuvio One y en AIO).
 */

enum SagaPage {
    static let width: CGFloat = 1440
    static let height: CGFloat = 810
}

/// Una pieza del camino, una curva cúbica.
struct RoadSegment: Equatable {
    let from: CGPoint
    let c1: CGPoint
    let c2: CGPoint
    let to: CGPoint
}

/// Paradas seguidas con el mismo grupo. [offset] es el lugar de la primera en la ruta.
struct RoadChapter: Equatable {
    let title: String
    let offset: Int
    let stops: [FranchiseStop]
    /// Para el gran título de la saga, cuya tarjeta abre su tramo de camino.
    var finale: FranchiseFinale? = nil

    var cast: [(character: FranchiseCharacter, stop: FranchiseStop)] {
        Array(stops.flatMap { s in s.node.introduces.map { (character: $0, stop: s) } }.prefix(9))
    }

    static func == (lhs: RoadChapter, rhs: RoadChapter) -> Bool {
        lhs.title == rhs.title && lhs.offset == rhs.offset && lhs.stops == rhs.stops && lhs.finale == rhs.finale
    }
}

enum Road {
    static let width: CGFloat = 1144
    static let left: CGFloat = (SagaPage.width - width) / 2
    static let tileW: CGFloat = 132
    static let tileH: CGFloat = 198
    static let step: CGFloat = 244
    private static let amplitude: CGFloat = 270
    private static let top: CGFloat = 40

    static func x(_ index: Int) -> CGFloat { width / 2 + amplitude * CGFloat(sin(Double(index) * 0.78)) }
    static func y(_ inChapter: Int) -> CGFloat { top + tileH / 2 + CGFloat(inChapter) * step }

    static func height(count: Int, more: Bool) -> CGFloat { y(count - 1) + tileH / 2 + (more ? 72 : 48) }

    /// El camino desde la tarjeta de arriba, por cada parada, y hasta la siguiente tarjeta cuando la hay.
    static func points(offset: Int, count: Int, more: Bool) -> [CGPoint] {
        var out = [CGPoint(x: x(offset), y: 0)]
        for i in 0..<count { out.append(CGPoint(x: x(offset + i), y: y(i))) }
        if more { out.append(CGPoint(x: x(offset + count), y: height(count: count, more: true))) }
        return out
    }

    /// Catmull-Rom por [p] en curvas cúbicas; la pieza i termina en el punto i + 1.
    static func segments(_ p: [CGPoint]) -> [RoadSegment] {
        guard p.count > 1 else { return [] }
        return (0..<(p.count - 1)).map { i in
            let a = p[max(0, i - 1)]
            let b = p[i]
            let c = p[i + 1]
            let d = p[min(p.count - 1, i + 2)]
            return RoadSegment(
                from: b,
                c1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
                c2: CGPoint(x: c.x - (d.x - b.x) / 6, y: c.y - (d.y - b.y) / 6),
                to: c
            )
        }
    }

    /// Cuántas piezas van encendidas: hasta la última parada vista, y hacia afuera si el capítulo terminó.
    static func lit(_ stops: [FranchiseStop], segmentCount: Int) -> Int {
        guard let last = stops.lastIndex(where: \.isWatched) else { return 0 }
        return last == stops.count - 1 ? segmentCount : last + 1
    }

    static func chapters(_ stops: [FranchiseStop], untitled: String, finale: FranchiseFinale? = nil) -> [RoadChapter] {
        var out: [RoadChapter] = []
        var start = 0
        guard !stops.isEmpty else { return [] }
        for i in 1...stops.count {
            if i == stops.count || stops[i].node.group != stops[start].node.group || stops[i].node.key == FranchiseFinale.finaleKey {
                let group = stops[start].node.group
                out.append(RoadChapter(
                    title: group.isEmpty ? untitled : group,
                    offset: start,
                    stops: Array(stops[start..<i]),
                    finale: stops[start].node.key == FranchiseFinale.finaleKey ? finale : nil
                ))
                start = i
            }
        }
        return out
    }
}

/// Lo que está resaltado.
enum RoadFocus: Hashable {
    case continueRoute
    case details
    case pack(String)
    case route(String)
    case stop(Int)
}

/// A dónde lleva cada flecha.
struct RoadNavigator {
    let hasContinue: Bool
    let packs: [String]
    let routes: [String]
    let pack: String
    let route: String
    let stopCount: Int

    enum Move: Equatable {
        case to(RoadFocus)
        /// Más allá de la última parada: se enseña dónde termina el camino, sin mover el resaltado.
        case end
        case stay
    }

    var first: RoadFocus { hasContinue ? .continueRoute : .details }

    /// Deja el resaltado en algo que todavía existe.
    func valid(_ f: RoadFocus) -> RoadFocus {
        switch f {
        case .continueRoute: return first
        case .details: return f
        case .pack(let id): return packs.contains(id) ? f : .pack(pack)
        case .route(let id): return routes.contains(id) ? f : .route(route)
        case .stop(let i): return stopCount > 0 ? .stop(min(max(i, 0), stopCount - 1)) : first
        }
    }

    func move(_ f: RoadFocus, dx: Int, dy: Int) -> Move {
        switch f {
        // En el camino cualquier flecha lo sigue, una parada a la vez.
        case .stop(let index):
            let next = index + (dx != 0 ? dx : dy)
            if next < 0 { return dy != 0 ? .to(.route(route)) : .stay }
            if next >= stopCount { return .end }
            return .to(.stop(next))
        case .continueRoute, .details:
            if dy > 0 { return .to(.pack(pack)) }
            if dx > 0, f == .continueRoute { return .to(.details) }
            if dx < 0, f == .details, hasContinue { return .to(.continueRoute) }
            return .stay
        case .pack(let id):
            if dy > 0 { return .to(.route(route)) }
            if dy < 0 { return .to(first) }
            guard let i = packs.firstIndex(of: id), packs.indices.contains(i + dx) else { return .stay }
            return .to(.pack(packs[i + dx]))
        case .route(let id):
            if dy > 0 { return stopCount > 0 ? .to(.stop(0)) : .stay }
            if dy < 0 { return .to(.pack(pack)) }
            guard let i = routes.firstIndex(of: id), routes.indices.contains(i + dx) else { return .stay }
            return .to(.route(routes[i + dx]))
        }
    }
}

/// La página entera, de arriba abajo: la portada, las pestañas, luego la tarjeta y el camino de cada capítulo, y el final.
struct RoadPage {
    static let heroH: CGFloat = 632

    let chapters: [RoadChapter]
    /// El título que aún no se estrena, al final de todo. Ya estrenado, abre el último capítulo.
    let ending: FranchiseFinale?
    let packsY: CGFloat
    let routesY: CGFloat
    let cardY: [CGFloat]
    let roadY: [CGFloat]
    let finaleY: CGFloat
    let height: CGFloat

    init(chapters: [RoadChapter], finale: FranchiseFinale?) {
        self.chapters = chapters
        let ending = chapters.contains(where: { $0.finale != nil }) ? nil : finale
        self.ending = ending
        let packsY = Self.heroH + 22
        let routesY = packsY + 56
        self.packsY = packsY
        self.routesY = routesY
        var y = routesY + 58 + 26
        var cards: [CGFloat] = []
        var roads: [CGFloat] = []
        for (i, c) in chapters.enumerated() {
            cards.append(y)
            let roadTop = y + Self.cardHeight(c)
            roads.append(roadTop)
            let more = i < chapters.count - 1 || ending != nil
            y = roadTop + Road.height(count: c.stops.count, more: more)
        }
        cardY = cards
        roadY = roads
        finaleY = y
        height = y + (ending.map(Self.finaleHeight) ?? 0) + 90
    }

    func continues(_ chapter: Int) -> Bool { chapter < chapters.count - 1 || ending != nil }

    var maxScroll: CGFloat { max(height - SagaPage.height, 0) }

    func scroll(for f: RoadFocus) -> CGFloat {
        let raw: CGFloat
        switch f {
        case .continueRoute, .details: raw = 0
        case .pack, .route: raw = 420
        case .stop(let index):
            guard !chapters.isEmpty else { raw = 0; break }
            let c = max(chapters.lastIndex(where: { $0.offset <= index }) ?? 0, 0)
            let inChapter = index - chapters[c].offset
            let center = roadY[c] + Road.y(inChapter)
            // La primera parada de un capítulo enseña también su tarjeta, cuando caben las dos; las demás van al centro.
            if inChapter == 0 && center + 130 - cardY[c] < SagaPage.height - 30 {
                raw = cardY[c] - 24
            } else {
                raw = center - SagaPage.height / 2
            }
        }
        return min(max(raw, 0), maxScroll)
    }

    /// El capítulo y el lugar dentro de él de la parada [index].
    func place(of index: Int) -> (chapter: Int, inChapter: Int)? {
        guard let c = chapters.lastIndex(where: { $0.offset <= index }) else { return nil }
        return (c, index - chapters[c].offset)
    }

    static func cardHeight(_ c: RoadChapter) -> CGFloat {
        if let f = c.finale { return finaleHeight(f) }
        return c.cast.isEmpty ? 248 : 462
    }

    static func finaleHeight(_ f: FranchiseFinale) -> CGFloat {
        finaleTop(f) + (f.title.count > 24 ? 170 : 116) + 120 + (f.character?.image != nil ? 180 : 0) + (f.character != nil ? 64 : 0)
    }

    static func finaleTop(_ f: FranchiseFinale) -> CGFloat { f.backdrop != nil ? 330 : 80 }
}
