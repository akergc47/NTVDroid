import Foundation
import Combine

/*
 * Mapas de sagas. Las sagas son las de Doomsday (tjklint/jellyfin-doomsday, GPL-3.0) que trae Nuvio One,
 * más las de series propias (Resources/Sagas/sagas-propias.json) y, con la clave de TMDB de tu cuenta de
 * Nuvio, las colecciones de películas de TMDB de la lista [SagaCatalog.moreSagas]. Las fuentes para verlas
 * son las de tus complementos: la saga solo acomoda.
 *
 * Lo visto: solo cuenta lo que se vio después de la primera vez que se abrió esto en el perfil
 * ([SagaCatalog.startedAt]). Lo de antes no se lee, así que cada saga empieza en blanco y se sigue
 * desde que empiezas a verla.
 */

// MARK: - Ajustes

enum SagaSettings {
    static let homeRowKey = "nuvio.sagas.homeRow"
    static let searchKey = "nuvio.sagas.search"
    static let detailsKey = "nuvio.sagas.details"
    static let tmdbKey = "nuvio.sagas.tmdbCollections"
    static let lockedStopsKey = "nuvio.sagas.lockedStops"
    static let soundKey = "nuvio.sagas.navigationSound"
    static let changedNotification = Notification.Name("nuvio.sagas.settings.changed")

    private static func bool(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    /// La fila «Sagas» en el Inicio, después de Continuar viendo.
    static var showsHomeRow: Bool { bool(homeRowKey) }
    /// Las portadas «Saga - X» entre los resultados de Buscar.
    static var showsInSearch: Bool { bool(searchKey) }
    /// La portada «Saga - X» al final de la ficha.
    static var showsInDetails: Bool { bool(detailsKey) }
    /// Más sagas de películas armadas con las colecciones de TMDB.
    static var usesTmdbCollections: Bool { bool(tmdbKey) }
    /// Las paradas aún no alcanzadas se ven con candado (se abren igual).
    static var showsLockedStops: Bool { bool(lockedStopsKey) }
    /// El clic al moverse por el mapa de una saga.
    static var navigationSound: Bool { bool(soundKey) }
}

// MARK: - Estado para dibujar

/// Una saga como se ve en una fila: su ruta, sus paradas y cuántas van vistas.
struct SagaCover: Identifiable, Equatable {
    let pack: FranchisePack
    let route: FranchiseRoute
    let stops: [FranchiseStop]
    let watched: Int

    var id: String { pack.id }
    var inProgress: Bool {
        watched < stops.count && (watched > 0 || stops.contains { $0.status == .inProgress })
    }
    var next: FranchiseStop? { FranchiseProgress.nextUp(stops) }
    var part: Double { stops.isEmpty ? 0 : Double(watched) / Double(stops.count) }

    /// «13 títulos» o, ya empezada, «3 de 13 vistos».
    var progressLine: String {
        watched > 0 ? "\(watched) de \(stops.count) vistos" : SagaText.titles(stops.count)
    }
}

/// Todo con lo que se dibujan los mapas.
struct SagaState: Equatable {
    let packs: [FranchisePack]
    let routeChoices: [String: String]
    let watched: SagaWatchedSnapshot
    /// Episodios por temporada de cada serie, por su id de contenido.
    let counts: [String: [Int: Int]]

    func pack(_ id: String) -> FranchisePack? { packs.first { $0.id == id } }
    func route(_ p: FranchisePack) -> FranchiseRoute { p.route(routeChoices[p.id]) }

    func stops(_ p: FranchisePack, route r: FranchiseRoute? = nil) -> [FranchiseStop] {
        p.nodes(of: r ?? route(p)).map { FranchiseProgress.resolve($0, watched: watched, counts: counts[$0.contentId]) }
    }

    func cover(_ p: FranchisePack) -> SagaCover {
        let r = route(p)
        let s = stops(p, route: r)
        return SagaCover(pack: p, route: r, stops: s, watched: s.filter(\.isWatched).count)
    }

    /// Las de la fila: las que vas viendo primero, luego las de la app por popularidad y al final las de TMDB.
    func covers() -> [SagaCover] {
        packs.map(cover).sorted { a, b in
            if a.inProgress != b.inProgress { return a.inProgress }
            if a.pack.origin != b.pack.origin { return a.pack.origin.rawValue < b.pack.origin.rawValue }
            return a.pack.popularity > b.pack.popularity
        }
    }
}

/// Lo que dice la portada de saga al final de una ficha y lo que abre.
struct SagaForDetails: Equatable {
    /// «Rambo».
    let name: String
    /// «5 películas» (o «12 títulos» si también hay series).
    let count: String
    /// «1982 – 2019».
    let years: String?
    let backdrop: String?
    let pack: FranchisePack
    /// Armada desde la colección de la ficha: se agrega a las sagas al abrirla.
    let isNew: Bool
    /// Los ids con que se reconoce este título en el camino (en minúsculas).
    let here: [String]
}

/// Lo que pide abrir el mapa de una saga.
struct SagaMapRequest: Equatable, Hashable {
    let packId: String
    /// Abierto desde la ficha de un título: sus ids. Esa parada lleva «Esta película» y el mapa empieza en ella.
    var here: [String] = []
    /// Cada apertura nueva (no un regreso) lleva su propio número, para empezar con el enfoque limpio.
    var session: Int = 0
}

// MARK: - Catálogo

@MainActor
final class SagaCatalog: ObservableObject {
    static let shared = SagaCatalog()

    /// Las sagas de películas que se buscan en las colecciones de TMDB (con clave). Las que ya están arriba se saltan solas.
    static let moreSagas = [
        "Toy Story", "Pirates of the Caribbean", "Shrek", "The Godfather", "Back to the Future", "The Terminator", "Die Hard",
        "The Bourne", "Lethal Weapon", "Rambo", "Planet of the Apes (Reboot)", "Ocean's", "The Hangover", "Saw", "Scream", "Halloween",
        "Insidious", "Paranormal Activity", "Resident Evil", "Underworld", "Blade", "Kill Bill", "Bad Boys", "Rush Hour",
        "Night at the Museum", "Cars", "Finding Nemo", "The Incredibles", "Frozen", "Despicable Me", "Minions", "Ice Age", "Madagascar",
        "Kung Fu Panda", "How to Train Your Dragon", "Hotel Transylvania", "Taken", "The Expendables", "Kingsman", "Jumanji",
        "Men in Black", "Ghostbusters", "The Mummy", "Child's Play", "A Nightmare on Elm Street", "Friday the 13th",
        "The Texas Chainsaw Massacre", "The Purge", "Sherlock Holmes", "Now You See Me", "Divergent", "The Maze Runner",
        "The Chronicles of Narnia", "Twilight", "Deadpool", "Spider-Man", "The Amazing Spider-Man", "The Dark Knight", "Venom",
        "Dune", "Avatar", "Pitch Perfect", "Home Alone", "The Karate Kid", "Beverly Hills Cop", "Top Gun", "Jaws", "It", "The Ring",
        "Sonic the Hedgehog", "The Lion King", "Tron", "Meet the Parents", "Paddington", "The Equalizer", "Creed", "Puss in Boots",
    ]

    /// Las de la app; nil hasta leerlas.
    @Published private(set) var appPacks: [FranchisePack]?
    /// Las de TMDB ya armadas.
    @Published private(set) var tmdbPacks: [FranchisePack] = []
    /// Las colecciones de TMDB que salieron al buscar o desde una ficha (en esta sesión).
    @Published private(set) var searchedPacks: [FranchisePack] = []
    @Published private(set) var routeChoices: [String: String] = [:]
    /// Desde cuándo se cuenta lo visto en este perfil (la primera vez que se abrió esto).
    @Published private(set) var startedAt: Date = .distantFuture
    @Published private(set) var watched = SagaWatchedSnapshot()
    @Published private(set) var counts: [String: [Int: Int]] = [:]
    /// Foto de cada actor (por [faceKey]); vacía cuando se buscó y no hay.
    @Published private(set) var faces: [String: String] = [:]
    /// Sube con cada cambio que cambia lo que se dibuja.
    @Published private(set) var revision = 0

    private var started = false
    private var loadedProfile: String?
    private var requested = Set<String>()
    private var searching = Set<String>()
    private var observers: [NSObjectProtocol] = []
    private var watchedRefreshTask: Task<Void, Never>?

    private init() {}

    // MARK: Arranque

    func start() {
        guard !started else {
            reloadProfileIfNeeded()
            return
        }
        started = true
        let center = NotificationCenter.default
        for name in [ContinueWatchingStore.changedNotification, WatchedStore.changedNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.scheduleWatchedRefresh() }
            })
        }
        observers.append(center.addObserver(forName: ProfileSettings.activeProfileChangedNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reloadProfileIfNeeded() }
        })
        observers.append(center.addObserver(forName: SagaSettings.changedNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.bump() }
        })
        reloadProfileIfNeeded()
        Task.detached(priority: .utility) {
            let packs = Self.readBundledPacks()
            await MainActor.run {
                SagaCatalog.shared.appPacks = packs
                SagaCatalog.shared.bump()
            }
            // las de TMDB, despacio y una vez: lo que ya se buscó se queda en el disco
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await SagaCatalog.shared.buildTmdbPacks()
        }
    }

    private func bump() { revision &+= 1 }

    /// Todas, en el orden de la fila. nil mientras no se leen las de la app.
    var allPacks: [FranchisePack]? {
        guard let appPacks else { return nil }
        var seen = Set<String>()
        let tmdb = SagaSettings.usesTmdbCollections ? tmdbPacks : []
        return (appPacks + tmdb + searchedPacks).filter { seen.insert($0.id).inserted }
    }

    var state: SagaState? {
        guard let packs = allPacks else { return nil }
        return SagaState(packs: packs, routeChoices: routeChoices, watched: watched, counts: counts)
    }

    nonisolated private static func readBundledPacks() -> [FranchisePack] {
        var list: [FranchisePack] = []
        for name in ["packs", "sagas-propias"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Sagas")
                    ?? Bundle.main.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url) else { continue }
            for p in FranchisePackParser.parsePacks(data: data) where !list.contains(where: { $0.id == p.id }) {
                list.append(p)
            }
        }
        return list
    }

    // MARK: Lo guardado

    private static var baseFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Sagas", isDirectory: true)
    }

    private static var cacheFolder: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Sagas", isDirectory: true)
    }

    private var profileFolder: URL {
        let id = (ProfileSettings.activeProfileID ?? "default").replacingOccurrences(of: "/", with: "_")
        return Self.baseFolder.appendingPathComponent("perfil-\(id)", isDirectory: true)
    }

    private var stateFile: URL { profileFolder.appendingPathComponent("estado.json") }
    private static var tmdbFile: URL { cacheFolder.appendingPathComponent("tmdb.json") }
    private static var countsFile: URL { cacheFolder.appendingPathComponent("conteos.json") }
    private static var facesFile: URL { cacheFolder.appendingPathComponent("caras.json") }

    private func reloadProfileIfNeeded() {
        let profile = ProfileSettings.activeProfileID ?? "default"
        guard loadedProfile != profile else { return }
        loadedProfile = profile
        let object = (try? Data(contentsOf: stateFile)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        if let since = object?["inicio"] as? Double, since > 0 {
            startedAt = Date(timeIntervalSince1970: since)
        } else {
            startedAt = Date()
            saveState()
        }
        routeChoices = (object?["rutas"] as? [String: String]) ?? [:]
        if counts.isEmpty {
            if let data = try? Data(contentsOf: Self.countsFile),
               let raw = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Int]] {
                counts = raw.mapValues { Dictionary(uniqueKeysWithValues: $0.compactMap { k, v in Int(k).map { ($0, v) } }) }
            }
            if let data = try? Data(contentsOf: Self.facesFile),
               let raw = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                faces = raw
            }
        }
        refreshWatched()
    }

    private func saveState() {
        let object: [String: Any] = ["inicio": startedAt.timeIntervalSince1970, "rutas": routeChoices]
        Self.write(object, to: stateFile)
    }

    nonisolated private static func write(_ object: Any, to url: URL) {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    func chooseRoute(pack: String, route: String) {
        routeChoices[pack] = route
        saveState()
        bump()
    }

    /// Ajustes › Sagas › Empezar de nuevo: todo en blanco desde ahora, en este perfil.
    func resetProgress() {
        startedAt = Date()
        routeChoices = [:]
        saveState()
        refreshWatched()
    }

    /// Ajustes › Sagas › Borrar lo guardado: las colecciones de TMDB, los conteos y las caras.
    func clearCaches() {
        try? FileManager.default.removeItem(at: Self.cacheFolder)
        tmdbPacks = []
        searchedPacks = []
        counts = [:]
        faces = [:]
        requested.removeAll()
        searching.removeAll()
        bump()
        Task { await buildTmdbPacks() }
    }

    // MARK: Lo visto

    private func scheduleWatchedRefresh() {
        watchedRefreshTask?.cancel()
        watchedRefreshTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self.refreshWatched()
        }
    }

    /// Lo visto desde [startedAt], como lo pide el cálculo de cada parada.
    func refreshWatched() {
        let since = startedAt
        var snapshot = SagaWatchedSnapshot()
        func aliases(_ meta: NuvioMeta) -> [String] {
            var ids = [meta.id.lowercased()]
            if let imdb = meta.imdbId?.lowercased(), !imdb.isEmpty { ids.append(imdb) }
            if let tmdb = meta.tmdbId, tmdb > 0 { ids.append("tmdb:\(tmdb)") }
            return Array(Set(ids))
        }
        for item in WatchedStore.visibleItems() where item.watchedAt >= since {
            let ids = aliases(item.meta)
            if let season = item.season, let episode = item.episode {
                for id in ids { snapshot.episodes[id, default: []].insert(SagaEpisode(season: season, episode: episode)) }
            } else if !item.meta.isSeries {
                snapshot.movies.formUnion(ids)
            }
        }
        for item in ContinueWatchingStore.items() where item.lastWatchedAt >= since && !item.isUpNextEntry {
            let ids = aliases(item.meta)
            let fraction = item.duration > 0 ? min(max(item.position / item.duration, 0), 1) : 0
            if let season = item.season, let episode = item.episode {
                guard fraction > 0.01 || item.position > 30 else { continue }
                for id in ids { snapshot.startedEpisodes[id, default: []].insert(SagaEpisode(season: season, episode: episode)) }
            } else if !item.meta.isSeries, fraction > 0.01 {
                for id in ids where !snapshot.movies.contains(id) {
                    snapshot.startedMovies[id] = max(snapshot.startedMovies[id] ?? 0, fraction)
                }
            }
        }
        if snapshot != watched {
            watched = snapshot
            bump()
        }
        if let state { requestCounts(for: state) }
    }

    // MARK: Episodios y caras (TMDB, con la clave de tu cuenta)

    private var apiKey: String? {
        guard let key = TmdbDetailsService.resolvedApiKey()?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return nil }
        return key
    }

    var hasTmdb: Bool { apiKey != nil }

    private func tmdbJSON(_ path: String, query: [String: String] = [:]) async -> [String: Any]? {
        guard let key = apiKey else { return nil }
        var components = URLComponents(string: "https://api.themoviedb.org/3/\(path)")
        var items = [URLQueryItem(name: "api_key", value: key)]
        for (k, v) in query { items.append(URLQueryItem(name: k, value: v)) }
        components?.queryItems = items
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        guard let result = try? await URLSession.shared.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: result.0) as? [String: Any]
    }

    private var language: String { TmdbDetailsService.preferredLanguage }

    /// Episodios por temporada de las series que ya empezaste y de las que hace falta saberlo.
    func requestCounts(for state: SagaState) {
        var missing: [(String, Int)] = []
        for p in state.packs {
            for n in p.nodes where n.tv && n.episodeTo == nil && counts[n.contentId] == nil {
                guard let tmdb = n.tmdb else { continue }
                let ids = state.watched.ids(of: n)
                let touched = ids.contains { !(state.watched.episodes[$0] ?? []).isEmpty || !(state.watched.startedEpisodes[$0] ?? []).isEmpty }
                guard touched, requested.insert("c:\(n.contentId)").inserted else { continue }
                missing.append((n.contentId, tmdb))
            }
        }
        guard !missing.isEmpty else { return }
        Task { @MainActor in
            for (id, tmdb) in missing {
                guard let o = await tmdbJSON("tv/\(tmdb)"), let seasons = o["seasons"] as? [[String: Any]] else { continue }
                var map: [Int: Int] = [:]
                for s in seasons {
                    guard let n = s["season_number"] as? Int, n > 0, let c = s["episode_count"] as? Int, c > 0 else { continue }
                    map[n] = c
                }
                if !map.isEmpty { counts[id] = map }
            }
            let raw = counts.mapValues { Dictionary(uniqueKeysWithValues: $0.map { (String($0.key), $0.value) }) }
            Self.write(raw, to: Self.countsFile)
            bump()
        }
    }

    func faceKey(_ actor: String) -> String { actor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    /// Las fotos de quienes presentan estas paradas, del reparto de TMDB.
    func requestFaces(for nodes: [FranchiseNode]) {
        var seen = Set<String>()
        let missing = nodes.filter { n in
            n.tmdb != nil && seen.insert(n.contentId).inserted
                && n.introduces.contains { $0.image == nil && !$0.actor.isEmpty && faces[faceKey($0.actor)] == nil }
                && requested.insert("r:\(n.contentId)").inserted
        }
        guard !missing.isEmpty else { return }
        Task { @MainActor in
            for n in missing {
                guard let tmdb = n.tmdb else { continue }
                let path = n.tv ? "tv/\(tmdb)/aggregate_credits" : "movie/\(tmdb)/credits"
                guard let o = await tmdbJSON(path), let cast = o["cast"] as? [[String: Any]] else { continue }
                var byName: [String: String] = [:]
                for c in cast {
                    guard let name = c["name"] as? String, let photo = c["profile_path"] as? String, !photo.isEmpty else { continue }
                    byName[faceKey(name)] = "https://image.tmdb.org/t/p/w185\(photo)"
                }
                for c in n.introduces {
                    let k = faceKey(c.actor)
                    if faces[k] == nil { faces[k] = byName[k] ?? "" }
                }
            }
            Self.write(faces.filter { !$0.value.isEmpty }, to: Self.facesFile)
            bump()
        }
    }

    // MARK: TMDB

    private struct TmdbCollection {
        let id: Int
        let name: String
        let poster: String?
        let backdrop: String?
    }

    private func searchCollection(_ name: String) async -> TmdbCollection? {
        guard let o = await tmdbJSON("search/collection", query: ["query": name, "language": language]),
              let first = (o["results"] as? [[String: Any]])?.first, let id = first["id"] as? Int else { return nil }
        func img(_ p: Any?, _ size: String) -> String? {
            (p as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/\(size)\($0)" }
        }
        return TmdbCollection(
            id: id,
            name: (first["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? name,
            poster: img(first["poster_path"], "w500"),
            backdrop: img(first["backdrop_path"], "w1280")
        )
    }

    /// Las películas de la colección, de la más vieja a la más nueva, como el JSON guardado.
    private func collectionParts(_ id: Int) async -> [[String: Any]]? {
        guard let o = await tmdbJSON("collection/\(id)", query: ["language": language]),
              let parts = o["parts"] as? [[String: Any]] else { return nil }
        func img(_ p: Any?, _ size: String) -> String {
            (p as? String).flatMap { $0.isEmpty ? nil : "https://image.tmdb.org/t/p/\(size)\($0)" } ?? ""
        }
        return parts.sorted { ($0["release_date"] as? String ?? "9999").ifEmpty("9999") < ($1["release_date"] as? String ?? "9999").ifEmpty("9999") }
            .compactMap { t in
                guard let tid = t["id"] as? Int else { return nil }
                return [
                    "id": "tmdb:\(tid)",
                    "nombre": (t["title"] as? String) ?? "",
                    "anio": (t["release_date"] as? String) ?? "",
                    "poster": img(t["poster_path"], "w500"),
                    "fondo": img(t["backdrop_path"], "w1280"),
                ] as [String: Any]
            }
    }

    private static let accents: [UInt32] = [0xE5A100, 0x3FA7D6, 0xE4572E, 0x8E6CEF, 0x29BF8A, 0xE23E8A, 0x5B8DEF, 0xD9822B]
    private static let emblems = ["popcorn", "clapperboard", "drama-masks", "crystal-ball", "treasure-map", "hourglass"]

    /// [packId]: para una colección de la que no se sabe su id (la de una ficha); si no, «tmdb-» y su id.
    static func packFromTmdb(_ e: [String: Any], order: Int, packId: String? = nil) -> FranchisePack? {
        let rawId = (e["id"] as? Int).flatMap { $0 > 0 ? $0 : nil }
        guard let id = rawId ?? packId.map(stableHash) else { return nil }
        guard let name = collectionName(e["nombre"] as? String) else { return nil }
        guard let parts = e["partes"] as? [[String: Any]] else { return nil }
        var seen = Set<String>()
        let nodes: [FranchiseNode] = parts.enumerated().compactMap { k, t in
            let rawPartId = (t["id"] as? String) ?? ""
            let tid = Int(rawPartId.replacingOccurrences(of: "tmdb:", with: ""))
            guard let year = Int(((t["anio"] as? String) ?? "").prefix(4)) else { return nil }
            let title = (t["nombre"] as? String) ?? ""
            let imdb = rawPartId.hasPrefix("tt") ? rawPartId : nil
            guard !title.trimmingCharacters(in: .whitespaces).isEmpty, tid != nil || imdb != nil else { return nil }
            let key = "p\(tid.map(String.init) ?? String(k))"
            guard seen.insert(key).inserted else { return nil }
            return FranchiseNode(
                key: key, tmdb: tid, imdb: imdb, tv: false, title: title, year: year, group: name,
                seasons: [], episodeFrom: nil, episodeTo: nil, introduces: [],
                poster: (t["poster"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                backdrop: (t["fondo"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            )
        }
        guard nodes.count >= 2 else { return nil }
        return FranchisePack(
            id: packId ?? "tmdb-\(id)", name: name, shortName: name, category: "other", popularity: 40 - order / 4,
            accent: accents[id % accents.count], emblem: emblems[id % emblems.count], nodes: nodes,
            routes: [FranchiseRoute(id: "release", name: "Release order", keys: nodes.map(\.key))], finale: nil,
            origin: .tmdb,
            poster: (e["poster"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            backdrop: (e["fondo"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        )
    }

    /// Un número que no cambia entre aperturas (el `hashValue` de Swift sí cambia).
    static func stableHash(_ s: String) -> Int {
        var h: UInt32 = 5381
        for b in s.utf8 { h = (h &<< 5) &+ h &+ UInt32(b) }
        return Int(h & 0x7FFF_FFFF)
    }

    /// «Rambo - Colección», «Colección Rambo», «Rambo Collection» → «Rambo».
    static func collectionName(_ raw: String?) -> String? {
        guard var t = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        for suffix in [" - Colección", " (Colección)", " Collection", " - Collection", " - Coleccion", " (Collection)"] where t.hasSuffix(suffix) {
            t = String(t.dropLast(suffix.count))
        }
        for prefix in ["Colección ", "Coleccion "] where t.hasPrefix(prefix) {
            t = String(t.dropFirst(prefix.count))
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private var knownAppMovies: Set<Int> {
        Set((appPacks ?? []).flatMap { p in p.nodes.filter { !$0.tv }.compactMap(\.tmdb) })
    }

    private func buildTmdbPacks() async {
        guard SagaSettings.usesTmdbCollections, hasTmdb else { return }
        var saved = (try? Data(contentsOf: Self.tmdbFile)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let known = knownAppMovies
        let now = Date().timeIntervalSince1970
        var changed = false
        var built: [FranchisePack] = []
        for (i, name) in Self.moreSagas.enumerated() {
            var e = saved[name] as? [String: Any]
            let stale = e == nil || now - ((e?["en"] as? Double) ?? 0) > 30 * 86_400
            if stale {
                try? await Task.sleep(nanoseconds: 250_000_000)
                let found = await searchCollection(name)
                let parts: [[String: Any]]?
                if let found { parts = await collectionParts(found.id) } else { parts = nil }
                if found != nil && parts == nil { continue } // no se pudo leer: otra vez la próxima
                var entry: [String: Any] = ["en": now]
                if let found, let parts {
                    entry["id"] = found.id
                    entry["nombre"] = found.name
                    entry["poster"] = found.poster ?? ""
                    entry["fondo"] = found.backdrop ?? ""
                    entry["partes"] = parts
                }
                e = entry
                saved[name] = entry
                changed = true
            }
            if let e, let p = Self.packFromTmdb(e, order: i),
               p.nodes.filter({ $0.tmdb.map(known.contains) ?? false }).count * 2 < p.nodes.count,
               !built.contains(where: { $0.id == p.id }) {
                built.append(p)
                tmdbPacks = built
                bump()
            }
        }
        if changed { Self.write(saved, to: Self.tmdbFile) }
    }

    /// Una saga armada fuera de aquí (la colección de una ficha): queda entre las buscadas de esta sesión.
    func addSearched(_ p: FranchisePack) {
        guard !searchedPacks.contains(where: { $0.id == p.id }) else { return }
        searchedPacks.append(p)
        bump()
    }

    // MARK: Buscar

    static func normalized(_ t: String) -> String {
        let folded = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var out = ""
        var lastSpace = true
        for ch in folded {
            if ch.isLetter || ch.isNumber {
                out.append(ch)
                lastSpace = false
            } else if !lastSpace {
                out.append(" ")
                lastSpace = true
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Las sagas que coinciden con lo buscado: por su nombre primero y luego por el de alguno de sus títulos.
    func matches(_ text: String) -> [SagaCover] {
        guard SagaSettings.showsInSearch, let state else { return [] }
        let q = Self.normalized(text)
        guard q.count >= 2 else { return [] }
        var byName: [FranchisePack] = []
        var byTitle: [FranchisePack] = []
        for p in state.packs {
            let names = [Self.normalized(p.name), Self.normalized(p.shortName)]
            if names.contains(where: { $0.contains(q) || ($0.count >= 4 && q.contains($0)) }) {
                byName.append(p)
            } else if q.count >= 3, p.nodes.contains(where: { Self.normalized($0.title).contains(q) }) {
                byTitle.append(p)
            }
        }
        return (byName + byTitle).map(state.cover)
    }

    /// Con clave de TMDB: la colección de películas que se llame como lo buscado, armada como saga.
    func searchTmdb(_ text: String) async {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SagaSettings.showsInSearch, q.count >= 3, hasTmdb, searching.insert(q.lowercased()).inserted else { return }
        guard let found = await searchCollection(q) else { return }
        if (allPacks ?? []).contains(where: { $0.id == "tmdb-\(found.id)" }) { return }
        guard let parts = await collectionParts(found.id) else {
            searching.remove(q.lowercased())
            return
        }
        let e: [String: Any] = ["id": found.id, "nombre": found.name, "poster": found.poster ?? "", "fondo": found.backdrop ?? "", "partes": parts]
        guard let pack = Self.packFromTmdb(e, order: 0) else { return }
        // si es la misma de una saga de la app (Matrix, Rocky…), basta con esa
        let known = knownAppMovies
        if pack.nodes.filter({ $0.tmdb.map(known.contains) ?? false }).count * 2 >= pack.nodes.count { return }
        addSearched(pack)
    }

    // MARK: La saga de una ficha

    /// La saga de [meta] (una película, o una serie con saga propia), o nil si no tiene.
    func saga(for meta: NuvioMeta, collection: TmdbMovieCollection?) -> SagaForDetails? {
        guard SagaSettings.showsInDetails, let packs = allPacks else { return nil }
        var ids = Set([meta.id.lowercased()])
        if let imdb = meta.imdbId?.lowercased(), !imdb.isEmpty { ids.insert(imdb) }
        if let tmdb = meta.tmdbId, tmdb > 0 { ids.insert("tmdb:\(tmdb)") }
        let isSeries = meta.isSeries
        func has(_ p: FranchisePack) -> Bool { p.nodes.contains { $0.tv == isSeries && $0.matches(ids) } }
        let fromApp = packs.first { $0.origin == .app && has($0) } ?? packs.first { $0.origin != .app && has($0) }
        let pack: FranchisePack
        let isNew: Bool
        if let fromApp {
            pack = fromApp
            isNew = false
        } else if !isSeries, let collection, let built = Self.packFromCollection(collection) {
            pack = built
            isNew = true
        } else {
            return nil
        }
        let nodes = pack.nodes(of: pack.routes[0])
        guard nodes.count >= 2 else { return nil }
        // sin id que coincida: la que se llame igual o, si no, la única de su año
        var here = ids
        if !nodes.contains(where: { $0.matches(ids) }) {
            let name = Self.normalized(meta.name)
            var same = nodes.filter { $0.tv == isSeries && Self.normalized($0.title) == name }
            if same.isEmpty, let year = meta.year { same = nodes.filter { $0.tv == isSeries && $0.year == year } }
            if same.count == 1 { here.formUnion(same[0].ids.map { $0.lowercased() }) }
        }
        let years = nodes.map(\.year)
        let lo = years.min() ?? 0
        let hi = years.max() ?? 0
        let allMovies = nodes.allSatisfy { !$0.tv }
        let count = allMovies ? (nodes.count == 1 ? "1 película" : "\(nodes.count) películas") : SagaText.titles(nodes.count)
        return SagaForDetails(
            name: pack.name, count: count, years: lo == hi ? "\(lo)" : "\(lo) – \(hi)",
            backdrop: pack.backdrop ?? SagaArt.url(nodes[0], kind: .background) ?? meta.backgroundUrl,
            pack: pack, isNew: isNew, here: Array(here).sorted()
        )
    }

    /// La colección de la ficha («Rambo - Colección» y sus películas) como saga.
    static func packFromCollection(_ c: TmdbMovieCollection) -> FranchisePack? {
        guard let name = collectionName(c.name), c.items.count >= 2 else { return nil }
        let parts: [[String: Any]] = c.items.map { item in
            [
                "id": item.id,
                "nombre": item.name,
                "anio": item.year ?? "",
                "poster": item.posterURL ?? "",
                "fondo": item.backdropURL ?? "",
            ]
        }.sorted { (($0["anio"] as? String) ?? "9999").ifEmpty("9999") < (($1["anio"] as? String) ?? "9999").ifEmpty("9999") }
        let e: [String: Any] = ["id": c.id, "nombre": name, "poster": c.posterURL ?? "", "fondo": c.backdropURL ?? "", "partes": parts]
        return packFromTmdb(e, order: 0)
    }

    /// Abre la saga de una ficha: la agrega a las de esta sesión si se armó ahí mismo.
    func open(_ saga: SagaForDetails) -> SagaMapRequest {
        if saga.isNew { addSearched(saga.pack) }
        return SagaMapRequest(packId: saga.pack.id, here: saga.here, session: SagaMapMemory.nextSession())
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

// MARK: - Textos

enum SagaText {
    static func titles(_ n: Int) -> String { n == 1 ? "1 título" : "\(n) títulos" }
    static func routes(_ n: Int) -> String { n == 1 ? "1 ruta" : "\(n) rutas" }

    /// Las palabras de Doomsday que vienen en inglés, en español.
    static func spanish(_ name: String) -> String {
        switch name {
        case "Release order": return "Orden de estreno"
        case "Story order": return "Orden de la historia"
        case "Chronological": return "Cronológico"
        case "Timeline": return "Línea de tiempo"
        case "In-universe": return "Dentro de la historia"
        case "Broadcast order", "Air order": return "Orden de emisión"
        case "Main series only": return "Solo la serie principal"
        case "Just the crossovers": return "Solo los crossovers"
        case "The film saga": return "Las películas"
        case "The five films": return "Las cinco películas"
        case "Batman only": return "Solo Batman"
        case "Machete order": return "Orden Machete"
        default: return name
        }
    }

    static func status(_ s: StopStatus) -> String? {
        switch s {
        case .watched: return "Visto"
        case .inProgress: return "Viendo"
        case .notStarted: return nil
        }
    }

    static func part(_ n: FranchiseNode) -> String? { n.partLabel ?? (n.tv ? "Serie" : nil) }

    /// Nada para lo que no has empezado.
    static func progress(_ s: FranchiseStop) -> String? {
        if s.status == .inProgress, let total = s.totalEpisodes, s.watchedEpisodes > 0 {
            return "\(s.watchedEpisodes) de \(total) vistos"
        }
        return status(s.status)
    }

    static func continueLabel(_ next: FranchiseStop?) -> String {
        next?.episodeLabel.map { "Continuar ruta · \($0)" } ?? "Continuar ruta"
    }
}

// MARK: - Imágenes

enum SagaArt {
    enum Kind: String { case poster, background, logo }

    /// El arte de siempre de un título por su IMDb, el mismo de donde salen los pósteres de los complementos.
    static func url(_ node: FranchiseNode, kind: Kind) -> String? {
        if let imdb = node.imdb {
            switch kind {
            case .poster: return "https://images.metahub.space/poster/medium/\(imdb)/img"
            case .background: return "https://images.metahub.space/background/medium/\(imdb)/img"
            case .logo: return "https://images.metahub.space/logo/medium/\(imdb)/img"
            }
        }
        switch kind {
        case .poster: return node.poster
        case .background: return node.backdrop
        case .logo: return nil
        }
    }

    static func tmdb(_ path: String, size: String) -> String {
        path.hasPrefix("http") ? path : "https://image.tmdb.org/t/p/\(size)/\(path.hasPrefix("/") ? String(path.dropFirst()) : path)"
    }

    /// Las sagas de la app que traen su propio logo (Resources/Sagas/logos).
    static let ownLogos: Set<String> = ["mcu", "harry-potter", "middle-earth", "indiana-jones", "james-bond", "monsterverse", "dceu", "arrowverse", "dcau"]

    /// El título cuyo logo es el de la saga (Nuvio One).
    static let titleLogos: [String: String] = [
        "alien-predator": "tt0370263", "avatar-last-airbender": "tt0417299", "battlestar-galactica": "tt0407362",
        "blade-runner": "tt0083658", "breaking-bad": "tt0903747", "conjuring": "tt1457767", "doctor-who": "tt0436992",
        "evil-dead": "tt0083907", "fast-and-furious": "tt1013752", "final-destination": "tt0195714",
        "hunger-games": "tt1392170", "john-wick": "tt2911666", "jurassic-park": "tt0107290", "mad-max": "tt0079501",
        "matrix": "tt0133093", "mission-impossible": "tt0117060", "rocky": "tt0075148", "stargate": "tt0111282",
        "startrek": "tt0060028", "starwars": "tt0076759", "the-boys": "tt1190634", "transformers": "tt0418279",
        "unbreakable": "tt0217869", "xmen": "tt0120903", "dexter": "tt0773262", "game-of-thrones": "tt0944947",
        "the-walking-dead": "tt1520211",
    ]

    /// El logo de la saga: el suyo (un archivo de la app), el de su título principal o (las de TMDB) ninguno.
    static func logo(_ pack: FranchisePack) -> URL? {
        if ownLogos.contains(pack.id) {
            return Bundle.main.url(forResource: pack.id, withExtension: "webp", subdirectory: "Sagas/logos")
                ?? Bundle.main.url(forResource: pack.id, withExtension: "webp")
        }
        return titleLogos[pack.id].flatMap { URL(string: "https://images.metahub.space/logo/medium/\($0)/img") }
    }
}

// MARK: - Tarjetas de saga en filas de títulos

/// Una saga dentro de las filas y la búsqueda de Nuvio: un título de tipo «nuviosaga» que se dibuja con su portada.
enum SagaMeta {
    static let type = "nuviosaga"
    static let idPrefix = "nuviosaga:"
    static let homeSectionId = "nuvio_sagas"

    static func isSaga(_ meta: NuvioMeta) -> Bool { meta.type == type }
    static func isSaga(type: String) -> Bool { type == Self.type }
    static func packId(from id: String) -> String? { id.hasPrefix(idPrefix) ? String(id.dropFirst(idPrefix.count)) : nil }

    /// La saga como título: el encabezado del Inicio enseña su nombre, cómo va y lo que sigue.
    static func meta(_ c: SagaCover, prefix: String = "") -> NuvioMeta {
        let up = c.next
        let upTitle = up.map { ([$0.node.title] + [$0.episodeLabel].compactMap { $0 }).joined(separator: " ") }
        let line: String
        if up == nil { line = "Ya la viste completa" }
        else if up?.status == .inProgress { line = "Sigue con: \(upTitle ?? "")" }
        else if c.watched > 0 { line = "Lo que sigue: \(upTitle ?? "")" }
        else { line = "Empieza con: \(upTitle ?? "")" }
        let meta = [c.progressLine, SagaText.routes(c.pack.routes.count), SagaText.spanish(c.route.name)].joined(separator: " · ")
        let background = (up ?? c.stops.last).flatMap { SagaArt.url($0.node, kind: .background) } ?? c.pack.backdrop
        let years = c.stops.map(\.node.year)
        return NuvioMeta(
            id: idPrefix + c.pack.id,
            name: prefix + c.pack.name,
            description: "\(line)\n\(meta)",
            posterUrl: nil,
            backgroundUrl: background,
            logoUrl: nil,
            type: type,
            year: years.min(),
            genres: ["Saga"],
            releaseInfo: years.isEmpty ? nil : (years.min() == years.max() ? "\(years.min()!)" : "\(years.min()!)–\(years.max()!)"),
            posterShape: "poster"
        )
    }
}
