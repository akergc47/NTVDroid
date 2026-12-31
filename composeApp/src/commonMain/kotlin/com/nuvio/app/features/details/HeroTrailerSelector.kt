package com.nuvio.app.features.details

/**
 * El tráiler de la ficha. NTVDroid: primero en español latino, luego en español de España y, si no hay, en el
 * idioma original del título ([originalLanguage], el código iso de TMDB; puede venir como nombre).
 */
internal fun selectHeroTrailer(trailers: List<MetaTrailer>, originalLanguage: String? = null): MetaTrailer? {
    val original = originalLanguage?.trim()?.lowercase()?.takeIf { it.length in 2..3 }
    return trailers
        .asSequence()
        .filter { it.isPlayableYouTubeTrailerCandidate() }
        .maxWithOrNull(
            compareBy<MetaTrailer>(
                { it.languagePriority(original) },
                { it.heroTrailerPriority() },
                { it.publishedAt.orEmpty() },
                { it.size ?: 0 },
                { it.name },
            ),
        )
}

/** Español latino > español > idioma original > inglés > el resto. */
internal fun MetaTrailer.languagePriority(original: String?): Int {
    val lang = language?.lowercase()
    val spain = region.equals("ES", ignoreCase = true) || name.contains("España", ignoreCase = true) || name.contains("Castellano", ignoreCase = true)
    val latino = name.contains("latino", ignoreCase = true) || name.contains("latinoam", ignoreCase = true)
    return when {
        lang == "es" && (latino || !spain) -> 5
        lang == "es" -> 4
        original != null && lang == original -> 3
        lang == null || lang == "xx" -> 2
        lang == "en" -> 1
        else -> 0
    }
}


internal fun MetaTrailer.youtubePlaybackUrl(): String =
    key.takeIf { it.startsWith("http://") || it.startsWith("https://") }
        ?: "https://www.youtube.com/watch?v=$key"

private fun MetaTrailer.isPlayableYouTubeTrailerCandidate(): Boolean =
    key.isNotBlank() && site.equals("YouTube", ignoreCase = true)

private fun MetaTrailer.heroTrailerPriority(): Int {
    val isSeriesTrailer = seasonNumber != null
    val isTrailerType = type.equals("Trailer", ignoreCase = true)
    return when {
        !isSeriesTrailer && isTrailerType && official -> 70
        !isSeriesTrailer && isTrailerType -> 60
        !isSeriesTrailer && official -> 50
        !isSeriesTrailer -> 40
        isTrailerType && official -> 30
        isTrailerType -> 20
        official -> 10
        else -> 0
    }
}
