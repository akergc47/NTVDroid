import Foundation

// Mapas de sagas: el formato de los packs es el de Doomsday (tjklint/jellyfin-doomsday, GPL-3.0),
// como lo trae Nuvio One (Android TV) y lo sigue AIO. Ver Resources/Sagas/AVISO.md.

/// Una saga: sus títulos y las rutas (órdenes) en que se pueden ver.
struct FranchisePack: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let shortName: String
    let category: String
    let popularity: Int
    /// 0xRRGGBB.
    let accent: UInt32
    let emblem: String
    let nodes: [FranchiseNode]
    let routes: [FranchiseRoute]
    let finale: FranchiseFinale?
    /// Las de la app (Doomsday y las propias) o una colección de TMDB.
    var origin: SagaOrigin = .app
    /// Para una de TMDB: su póster y su fondo.
    var poster: String? = nil
    var backdrop: String? = nil

    /// La ruta con [id], o la primera cuando el pack ya no la tiene.
    func route(_ id: String?) -> FranchiseRoute {
        routes.first(where: { $0.id == id }) ?? routes[0]
    }

    /// Los títulos de la ruta y, ya estrenado, el título al que iba la saga.
    func nodes(of route: FranchiseRoute, today: String = FranchisePack.today()) -> [FranchiseNode] {
        let byKey = Dictionary(nodes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let list = route.keys.compactMap { byKey[$0] }
        guard let finale, finale.releaseDate <= today, let last = finale.node else { return list }
        if list.contains(where: { $0.tmdb == last.tmdb && $0.tv == last.tv }) { return list }
        return list + [last]
    }

    static func today() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}

struct FranchiseRoute: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let keys: [String]
}

enum SagaOrigin: Int, Sendable { case app = 0, tmdb = 1 }

struct FranchiseNode: Equatable, Hashable, Sendable {
    let key: String
    let tmdb: Int?
    let imdb: String?
    let tv: Bool
    let title: String
    let year: Int
    let group: String
    /// Las temporadas de esta parada; vacía = la serie entera (o una película).
    let seasons: [Int]
    let episodeFrom: Int?
    /// nil con [episodeFrom] = «de este episodio en adelante».
    let episodeTo: Int?
    let introduces: [FranchiseCharacter]
    /// Para las de TMDB, que no traen IMDb: sus imágenes.
    var poster: String? = nil
    var backdrop: String? = nil

    /// Todos los ids con que la app pudo guardar este título.
    var ids: [String] {
        var out: [String] = []
        if let imdb { out.append(imdb) }
        if let tmdb { out.append("tmdb:\(tmdb)") }
        return out
    }

    /// Lo que se pide a la ficha y a la búsqueda de fuentes.
    var contentId: String { ids.first ?? key }
    var contentType: String { tv ? "series" : "movie" }

    /// Un episodio que es parte de un crossover («Arrow: Heroes Join Forces»).
    var isCrossover: Bool { tv && episodeFrom != nil && episodeTo == episodeFrom && title.contains(":") }

    /// «T3 E1–7», «T1–6», «Especial»; nil para una película o una serie entera.
    var partLabel: String? {
        guard tv, !seasons.isEmpty else { return nil }
        if seasons == [0] {
            return (episodeFrom != nil && episodeTo == episodeFrom) ? "Especial" : "Especiales"
        }
        guard let from = episodeFrom else { return seasons.sagaRanges(prefix: "T") }
        let tail: String
        switch episodeTo {
        case nil: tail = "+"
        case .some(let to) where to == from: tail = ""
        case .some(let to): tail = "–\(to)"
        }
        return "T\(seasons[0]) E\(from)\(tail)"
    }

    func matches(_ ids: Set<String>) -> Bool {
        !ids.isEmpty && self.ids.contains { ids.contains($0.lowercased()) }
    }
}

struct FranchiseCharacter: Equatable, Hashable, Sendable {
    let name: String
    let actor: String
    let image: String?
}

/// El título al que va la saga. Ya estrenado, también es una parada del camino.
struct FranchiseFinale: Equatable, Sendable {
    static let finaleKey = "finale:"

    let title: String
    let releaseDate: String
    let streaming: Bool
    let backdrop: String?
    let introduces: [FranchiseCharacter]
    let tmdb: Int?
    let imdb: String?
    let tv: Bool

    var character: FranchiseCharacter? { introduces.first }

    var node: FranchiseNode? {
        guard tmdb != nil || imdb != nil else { return nil }
        return FranchiseNode(
            key: Self.finaleKey, tmdb: tmdb, imdb: imdb, tv: tv, title: title,
            year: Int(releaseDate.prefix(4)) ?? 0, group: "", seasons: [], episodeFrom: nil,
            episodeTo: nil, introduces: introduces
        )
    }
}

extension Array where Element == Int {
    /// «T1–6» para tres o más seguidas, «T1, T3» si no.
    func sagaRanges(prefix: String = "") -> String {
        if count > 2, let first, let last, last - first == count - 1 {
            return "\(prefix)\(first)–\(last)"
        }
        return map { "\(prefix)\($0)" }.joined(separator: ", ")
    }
}

/// Lee y revisa los packs. Cualquier cosa inesperada descarta el pack entero.
enum FranchisePackParser {
    static let defaultEmblem = "mask"
    static let defaultAccent: UInt32 = 0xE62429
    private static let maxNodes = 600
    static let categories = ["superheroes", "sci-fi", "fantasy", "horror", "other"]
    /// Los finales traen solo el id de TMDB; los pósteres y los complementos van por IMDb.
    private static let knownImdb: [Int: String] = [1003596: "tt21357150"]

    private struct Invalid: Error {}

    static func isSlug(_ s: String) -> Bool {
        guard (1...80).contains(s.count) else { return false }
        return s.unicodeScalars.allSatisfy { c in
            (c.value >= 97 && c.value <= 122) || (c.value >= 48 && c.value <= 57) || c.value == 45
        }
    }

    private static func isImdb(_ s: String) -> Bool {
        guard s.hasPrefix("tt") else { return false }
        let digits = s.dropFirst(2)
        return (7...10).contains(digits.count) && digits.allSatisfy(\.isNumber)
    }

    private static func isHex(_ s: String) -> Bool {
        s.count == 7 && s.hasPrefix("#") && s.dropFirst().allSatisfy(\.isHexDigit)
    }

    private static func isDate(_ s: String) -> Bool {
        let parts = s.split(separator: "-")
        return s.count == 10 && parts.count == 3 && parts.allSatisfy { $0.allSatisfy(\.isNumber) }
    }

    private static func isTmdbImage(_ s: String) -> Bool {
        let parts = s.split(separator: ".")
        guard parts.count == 2, ["jpg", "png"].contains(parts[1]) else { return false }
        return (10...64).contains(parts[0].count) && parts[0].allSatisfy { $0.isLetter || $0.isNumber }
    }

    static func parsePacks(data: Data) -> [FranchisePack] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let packs = root["packs"] as? [[String: Any]] else { return [] }
        return packs.compactMap { parse($0) }
    }

    static func parse(_ o: [String: Any], expectedId: String? = nil) -> FranchisePack? {
        try? parseOrThrow(o, expectedId: expectedId)
    }

    private static func text(_ o: [String: Any], _ key: String) throws -> String {
        guard let s = o[key] as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, s.count <= 200 else { throw Invalid() }
        return s
    }

    private static func int(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let d = v as? Double { return Int(d) }
        if let n = v as? NSNumber { return n.intValue }
        return nil
    }

    private static func parseOrThrow(_ o: [String: Any], expectedId: String?) throws -> FranchisePack {
        guard let id = o["id"] as? String, isSlug(id), expectedId == nil || id == expectedId else { throw Invalid() }
        guard let rawNodes = o["nodes"] as? [[String: Any]] else { throw Invalid() }
        let nodes = try rawNodes.map(node)
        guard (1...maxNodes).contains(nodes.count) else { throw Invalid() }
        let keys = Set(nodes.map(\.key))
        guard keys.count == nodes.count else { throw Invalid() }
        guard let routesJson = o["routes"] as? [String: Any] else { throw Invalid() }
        // El orden de las rutas es el del archivo: JSONSerialization no lo guarda, así que cada pack lo trae en «routeOrder».
        let routeIds = orderedKeys(routesJson, preferred: o["routeOrder"] as? [String])
        var routes: [FranchiseRoute] = []
        for routeId in routeIds {
            guard isSlug(routeId), let r = routesJson[routeId] as? [String: Any],
                  let list = r["keys"] as? [String] else { throw Invalid() }
            var seen = Set<String>()
            let distinct = list.filter { seen.insert($0).inserted }
            guard !distinct.isEmpty, distinct.allSatisfy({ keys.contains($0) }) else { throw Invalid() }
            routes.append(FranchiseRoute(id: routeId, name: try text(r, "name"), keys: distinct))
        }
        guard !routes.isEmpty else { throw Invalid() }
        let theme = o["theme"] as? [String: Any]
        let accent = (theme?["accent"] as? String) ?? ""
        guard accent.isEmpty || isHex(accent) else { throw Invalid() }
        var emblem = (theme?["emblem"] as? String) ?? ""
        if emblem.isEmpty { emblem = defaultEmblem }
        guard isSlug(emblem) else { throw Invalid() }
        let name = try text(o, "name")
        let shortRaw = (o["shortName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let category = (o["category"] as? String).flatMap { categories.contains($0) ? $0 : nil } ?? "other"
        return FranchisePack(
            id: id,
            name: name,
            shortName: shortRaw.isEmpty ? name : shortRaw,
            category: category,
            popularity: int(o["popularity"]) ?? 0,
            accent: accent.isEmpty ? defaultAccent : (UInt32(accent.dropFirst(), radix: 16) ?? defaultAccent),
            emblem: emblem,
            nodes: nodes,
            routes: routes,
            finale: try (o["finale"] as? [String: Any]).map(finale)
        )
    }

    private static func orderedKeys(_ dict: [String: Any], preferred: [String]?) -> [String] {
        if let preferred, Set(preferred) == Set(dict.keys) { return preferred }
        return dict.keys.sorted()
    }

    private static func node(_ o: [String: Any]) throws -> FranchiseNode {
        guard let key = o["key"] as? String, isSlug(key) else { throw Invalid() }
        guard let type = o["type"] as? String, type == "movie" || type == "tv" else { throw Invalid() }
        var imdb: String? = nil
        if let raw = o["imdb"] as? String, !raw.isEmpty {
            guard isImdb(raw) else { throw Invalid() }
            imdb = raw
        }
        let tmdb = int(o["tmdb"]).flatMap { $0 > 0 ? $0 : nil }
        guard imdb != nil || tmdb != nil else { throw Invalid() }
        var from: Int? = nil
        var to: Int? = nil
        if let range = o["episodeRange"] as? [String: Any] {
            guard let f = int(range["from"]), f > 0 else { throw Invalid() }
            from = f
            if let t = int(range["to"]) {
                guard t >= f else { throw Invalid() }
                to = t
            }
        }
        let rawSeasons = (o["seasons"] as? [Any])?.compactMap { int($0) } ?? []
        guard rawSeasons.allSatisfy({ $0 >= 0 }) else { throw Invalid() }
        guard let year = int(o["year"]) else { throw Invalid() }
        return FranchiseNode(
            key: key,
            tmdb: tmdb,
            imdb: imdb,
            tv: type == "tv",
            title: try text(o, "title"),
            year: year,
            group: (o["group"] as? String) ?? "",
            seasons: Array(Set(rawSeasons)).sorted(),
            episodeFrom: from,
            episodeTo: to,
            introduces: try ((o["introduces"] as? [[String: Any]]) ?? []).map(character)
        )
    }

    private static func character(_ o: [String: Any]) throws -> FranchiseCharacter {
        FranchiseCharacter(name: try text(o, "name"), actor: (o["actor"] as? String) ?? "", image: try image(o["image"] as? String))
    }

    private static func finale(_ o: [String: Any]) throws -> FranchiseFinale {
        guard let day = o["releaseDate"] as? String, isDate(day) else { throw Invalid() }
        let tmdb = int(o["tmdb"]).flatMap { $0 > 0 ? $0 : nil }
        var imdb: String? = nil
        if let raw = o["imdb"] as? String, !raw.isEmpty {
            guard isImdb(raw) else { throw Invalid() }
            imdb = raw
        }
        return FranchiseFinale(
            title: try text(o, "title"),
            releaseDate: day,
            streaming: (o["streaming"] as? Bool) ?? false,
            backdrop: try image(o["backdrop"] as? String),
            introduces: try ((o["introduces"] as? [[String: Any]]) ?? []).map(character),
            tmdb: tmdb,
            imdb: imdb ?? tmdb.flatMap { knownImdb[$0] },
            tv: (o["type"] as? String) == "tv"
        )
    }

    private static func image(_ name: String?) throws -> String? {
        guard let name, !name.isEmpty else { return nil }
        guard isTmdbImage(name) else { throw Invalid() }
        return name
    }
}

// MARK: - Progreso

enum StopStatus: Equatable, Sendable { case watched, inProgress, notStarted }

struct SagaEpisode: Hashable, Sendable {
    let season: Int
    let episode: Int
}

/// Lo que el perfil vio, de donde venga. Los ids van en minúsculas, con sus otros ids ya incluidos.
struct SagaWatchedSnapshot: Equatable, Sendable {
    var movies: Set<String> = []
    /// Películas empezadas y sin terminar: qué tanto, 0…1.
    var startedMovies: [String: Double] = [:]
    var episodes: [String: Set<SagaEpisode>] = [:]
    var startedEpisodes: [String: Set<SagaEpisode>] = [:]

    func ids(of node: FranchiseNode) -> Set<String> {
        Set(node.ids.map { $0.lowercased() })
    }

    var isEmpty: Bool { movies.isEmpty && startedMovies.isEmpty && episodes.isEmpty && startedEpisodes.isEmpty }
}

/// Un título del camino con dónde va este perfil en él.
struct FranchiseStop: Equatable, Sendable {
    let node: FranchiseNode
    let status: StopStatus
    var watchedEpisodes: Int = 0
    /// nil cuando no se sabe cuántos episodios tiene la parada.
    var totalEpisodes: Int? = nil
    /// Qué tanto, 0…1, mientras se ve.
    var fraction: Double = 0
    /// El episodio en que abre esta parada: el primero sin terminar de su tramo. nil en películas.
    var season: Int? = nil
    var episode: Int? = nil

    var isWatched: Bool { status == .watched }
    var episodeLabel: String? {
        guard let season, let episode else { return nil }
        return "T\(season) E\(episode)"
    }
}

enum FranchiseProgress {
    static func resolve(_ node: FranchiseNode, watched: SagaWatchedSnapshot, counts: [Int: Int]? = nil) -> FranchiseStop {
        let ids = watched.ids(of: node)
        if !node.tv {
            if ids.contains(where: { watched.movies.contains($0) }) { return FranchiseStop(node: node, status: .watched) }
            if let f = ids.compactMap({ watched.startedMovies[$0] }).first {
                return FranchiseStop(node: node, status: .inProgress, fraction: f)
            }
            return FranchiseStop(node: node, status: .notStarted)
        }
        var seen = Set<SagaEpisode>()
        for id in ids { for e in watched.episodes[id] ?? [] where covers(node, e) { seen.insert(e) } }
        let started = ids.contains { id in (watched.startedEpisodes[id] ?? []).contains { covers(node, $0) } }
        let from = node.episodeFrom ?? 1
        let seasons: [Int] = node.seasons.isEmpty ? (counts.map { $0.keys.filter { $0 > 0 }.sorted() } ?? []) : node.seasons
        let total: Int?
        if let to = node.episodeTo {
            total = to - from + 1
        } else if !seasons.isEmpty, let counts, seasons.allSatisfy({ (counts[$0] ?? 0) > 0 }) {
            total = max(1, seasons.reduce(0) { $0 + (counts[$1] ?? 0) } - (from - 1))
        } else {
            total = nil
        }
        let done = total.map { seen.count >= $0 } ?? false
        let at: SagaEpisode = done
            ? SagaEpisode(season: seasons.first ?? 1, episode: from)
            : firstUnseen(node, seasons: seasons, counts: counts, seen: seen)
        let status: StopStatus = done ? .watched : ((!seen.isEmpty || started) ? .inProgress : .notStarted)
        let fraction: Double
        if let total { fraction = Double(seen.count) / Double(total) } else { fraction = seen.isEmpty ? 0.05 : 0.4 }
        return FranchiseStop(
            node: node, status: status,
            watchedEpisodes: total.map { min(seen.count, $0) } ?? seen.count,
            totalEpisodes: total,
            fraction: fraction,
            season: at.season, episode: at.episode
        )
    }

    /// La parada que sigue: una ya empezada, si no la primera sin ver.
    static func nextUp(_ stops: [FranchiseStop]) -> FranchiseStop? {
        stops.first(where: { $0.status == .inProgress }) ?? stops.first(where: { $0.status != .watched })
    }

    static func covers(_ node: FranchiseNode, _ at: SagaEpisode) -> Bool {
        if node.seasons.isEmpty { if at.season < 1 { return false } } else if !node.seasons.contains(at.season) { return false }
        // un episodio inicial es de la primera temporada; uno final solo existe para una sola temporada
        if let from = node.episodeFrom, at.season == (node.seasons.first ?? 1), at.episode < from { return false }
        if let to = node.episodeTo { return at.episode <= to }
        return true
    }

    private static func firstUnseen(_ node: FranchiseNode, seasons: [Int], counts: [Int: Int]?, seen: Set<SagaEpisode>) -> SagaEpisode {
        let from = node.episodeFrom ?? 1
        // sin conteos no se sabe dónde acaba una temporada: ya empezada, se queda en la última empezada
        let list: [Int] = seasons.isEmpty
            ? { let s = Array(Set(seen.map(\.season))).sorted(); return s.isEmpty ? [1] : s }()
            : seasons
        for (i, s) in list.enumerated() {
            let first = i == 0 ? from : 1
            let last: Int
            if let to = node.episodeTo {
                last = to
            } else if let c = counts?[s] {
                last = c
            } else if list.dropFirst(i + 1).contains(where: { later in seen.contains { $0.season == later } }) {
                last = seen.filter { $0.season == s }.map(\.episode).max() ?? first
            } else {
                last = Int.max
            }
            var e = first
            while e <= last {
                if !seen.contains(SagaEpisode(season: s, episode: e)) { return SagaEpisode(season: s, episode: e) }
                if e == Int.max { break }
                e += 1
            }
        }
        return SagaEpisode(season: list[0], episode: from)
    }
}
