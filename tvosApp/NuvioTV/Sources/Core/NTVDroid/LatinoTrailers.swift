import Foundation

/// Tráilers en español latino para NTVDroid, sacados de TMDB:
/// 1. el tráiler doblado al español latino;
/// 2. si no hay, uno subtitulado al español (audio original, subtítulos en la imagen);
/// 3. si tampoco, el tráiler en su idioma original, y el reproductor pone los subtítulos
///    en español de YouTube cuando los tiene.
/// Nada de esto aplica cuando el idioma de los tráilers no es español.
enum LatinoTrailerKind: Sendable {
    case dubbed
    case subtitled
    case original
}

struct LatinoTrailerPick: Sendable {
    let videoId: String
    let kind: LatinoTrailerKind
}

enum LatinoTrailers {
    /// Países que TMDB usa para doblajes latinos.
    private static let latinCountries: Set<String> = [
        "MX", "US", "AR", "CO", "CL", "PE", "VE", "EC", "UY", "PY", "BO", "GT", "CR",
        "PA", "DO", "SV", "HN", "NI", "PR", "CU", "419"
    ]
    /// Idiomas que se piden a TMDB junto con el español, para encontrar el original.
    private static let requestedLanguages =
        "es,en,ja,ko,fr,it,de,pt,zh,cn,hi,ru,sv,da,no,fi,nl,pl,tr,th,id,ta,te,null"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var picks: [String: LatinoTrailerPick] = [:]
    nonisolated(unsafe) private static var misses: [String: Date] = [:]
    nonisolated(unsafe) private static var kinds: [String: LatinoTrailerKind] = [:]

    /// Si el idioma de los tráilers es español (latino o cualquier otro).
    static func isActive(language: String = TrailerSettings.resolvedLanguage()) -> Bool {
        TmdbMetadataLanguage.normalized(language).split(separator: "-").first?.lowercased() == "es"
    }

    /// Qué tipo de tráiler es un video que eligió esta búsqueda; nil si no salió de aquí.
    static func kind(of videoId: String?) -> LatinoTrailerKind? {
        guard let videoId else { return nil }
        lock.lock(); defer { lock.unlock() }
        return kinds[videoId]
    }

    /// Si el reproductor debe poner subtítulos en español a este tráiler.
    static func wantsSpanishCaptions(for videoId: String?) -> Bool {
        guard isActive() else { return false }
        switch kind(of: videoId) {
        case .dubbed?, .subtitled?: return false
        default: return true
        }
    }

    static func pick(for meta: NuvioMeta) async -> LatinoTrailerPick? {
        guard isActive(), let apiKey = TmdbDetailsService.resolvedApiKey() else { return nil }
        let mediaType = meta.isSeries ? "tv" : "movie"
        let cacheKey = "\(mediaType)|\(meta.id)|\(meta.tmdbId ?? 0)"
        lock.lock()
        if let cached = picks[cacheKey] { lock.unlock(); return cached }
        if let missed = misses[cacheKey], Date().timeIntervalSince(missed) < 600 { lock.unlock(); return nil }
        lock.unlock()

        guard let tmdbId = await tmdbId(for: meta, mediaType: mediaType),
              let details = await fetch(mediaType: mediaType, id: tmdbId, apiKey: apiKey),
              let best = choose(details) else {
            lock.lock(); misses[cacheKey] = Date(); lock.unlock()
            return nil
        }
        lock.lock()
        picks[cacheKey] = best
        kinds[best.videoId] = best.kind
        lock.unlock()
        return best
    }

    // MARK: - TMDB

    private struct Details: Decodable {
        let original_language: String?
        let videos: Videos?
    }

    private struct Videos: Decodable {
        let results: [Video]
    }

    private struct Video: Decodable {
        let key: String?
        let site: String?
        let type: String?
        let name: String?
        let iso_639_1: String?
        let iso_3166_1: String?
        let official: Bool?
        let published_at: String?
        let size: Int?
    }

    private static func tmdbId(for meta: NuvioMeta, mediaType: String) async -> Int? {
        if let id = meta.tmdbId, id > 0 { return id }
        if meta.id.hasPrefix("tmdb:") {
            let rest = meta.id.dropFirst(5)
            if let id = Int(rest.split(separator: ":").first ?? ""), id > 0 { return id }
        }
        let rawImdb = meta.imdbId ?? (meta.id.hasPrefix("tt") ? meta.id : nil)
        guard let rawImdb, let imdb = NuvioMeta.canonicalImdbID(from: rawImdb) else { return nil }
        return await TmdbDetailsService.pluginTmdbId(forImdb: imdb, mediaType: mediaType)
    }

    private static func fetch(mediaType: String, id: Int, apiKey: String) async -> Details? {
        var components = URLComponents(string: "https://api.themoviedb.org/3/\(mediaType)/\(id)")!
        components.queryItems = [
            URLQueryItem(name: "api_key", value: apiKey),
            URLQueryItem(name: "language", value: "es-MX"),
            URLQueryItem(name: "append_to_response", value: "videos"),
            URLQueryItem(name: "include_video_language", value: requestedLanguages)
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        guard let result = try? await URLSession.shared.data(for: request),
              let http = result.1 as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return try? JSONDecoder().decode(Details.self, from: result.0)
    }

    private static func choose(_ details: Details) -> LatinoTrailerPick? {
        let original = details.original_language?.lowercased() ?? "en"
        var best: (pick: LatinoTrailerPick, rank: [Int], published: String)?
        for video in details.videos?.results ?? [] {
            guard video.site?.caseInsensitiveCompare("YouTube") == .orderedSame,
                  let key = video.key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { continue }
            let type = video.type?.lowercased() ?? ""
            var typeRank: Int = 0
            if type == "trailer" { typeRank = 2 } else if type == "teaser" { typeRank = 1 }
            guard typeRank > 0, let classified = classify(video, original: original) else { continue }
            let kind = classified.0
            let kindRank = classified.1
            let name = folded(video.name ?? "")
            var latinoBonus: Int = 0
            if name.contains("latino") || name.contains("latam") { latinoBonus = 1 }
            var officialBonus: Int = 0
            if video.official == true { officialBonus = 1 }
            let size: Int = video.size ?? 0
            let rank: [Int] = [kindRank, typeRank, latinoBonus, officialBonus, size]
            let published = video.published_at ?? ""
            if let current = best {
                if rank.lexicographicallyPrecedes(current.rank) { continue }
                if rank == current.rank, published <= current.published { continue }
            }
            best = (LatinoTrailerPick(videoId: key, kind: kind), rank, published)
        }
        return best?.pick
    }

    /// Qué tipo de tráiler es y cuánto vale; nil para los que no sirven (doblaje de España, otros idiomas).
    private static func classify(_ video: Video, original: String) -> (LatinoTrailerKind, Int)? {
        let language = video.iso_639_1?.lowercased() ?? ""
        let country = video.iso_3166_1?.uppercased() ?? ""
        let name = folded(video.name ?? "")
        if language == "es" {
            let subtitled = name.contains("subtitul") || name.contains("vose") || name.contains("subs")
                || name.contains("legendado")
            if subtitled { return (.subtitled, 3) }
            let spain = name.contains("castellano") || name.contains("espana")
                || (country == "ES" && !name.contains("latino"))
            if spain { return nil }
            if latinCountries.contains(country) || country.isEmpty || name.contains("latino") || name.contains("doblad") {
                return (.dubbed, 4)
            }
            return nil
        }
        if language == original { return (.original, 2) }
        if language == "en" { return (.original, 1) }
        return nil
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es"))
    }
}
