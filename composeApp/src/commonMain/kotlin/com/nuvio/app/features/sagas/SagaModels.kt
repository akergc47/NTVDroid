package com.nuvio.app.features.sagas

import androidx.compose.runtime.Immutable
import com.nuvio.app.features.watched.WatchedClock
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/*
 * Mapas de sagas de NTVDroid (los mismos de la app de Apple TV y de AIO). Las sagas son las de Doomsday
 * (tjklint/jellyfin-doomsday, GPL-3.0) que trae Nuvio One, más las de series propias de AIO y, con una clave de
 * TMDB, colecciones de películas de TMDB. Las fuentes para verlas son las de tus complementos: la saga solo acomoda.
 */

/** Una saga: sus títulos y las rutas (órdenes) en que se pueden ver. El formato es el de Doomsday. */
@Immutable
data class FranchisePack(
    val id: String,
    val name: String,
    val shortName: String,
    val category: String,
    val popularity: Int,
    /** 0xFFRRGGBB. */
    val accent: Long,
    val emblem: String,
    val nodes: List<FranchiseNode>,
    val routes: List<FranchiseRoute>,
    val finale: FranchiseFinale?,
    val origin: SagaOrigin = SagaOrigin.App,
    val poster: String? = null,
    val backdrop: String? = null,
) {
    private val byKey: Map<String, FranchiseNode> = nodes.associateBy { it.key }

    fun route(id: String?): FranchiseRoute = routes.firstOrNull { it.id == id } ?: routes.first()

    /** Los títulos de la ruta y, una vez estrenado, el que la saga esperaba. */
    fun nodesOf(route: FranchiseRoute, today: String = SagaDates.today()): List<FranchiseNode> {
        val list = route.keys.mapNotNull(byKey::get)
        val last = finale?.takeIf { it.releaseDate <= today }?.node ?: return list
        return if (list.any { it.tmdb == last.tmdb && it.tv == last.tv }) list else list + last
    }
}

@Immutable
data class FranchiseRoute(val id: String, val name: String, val keys: List<String>)

enum class SagaOrigin { App, Tmdb }

@Immutable
data class FranchiseNode(
    val key: String,
    val tmdb: Int?,
    val imdb: String?,
    val tv: Boolean,
    val title: String,
    val year: Int,
    val group: String,
    /** Las temporadas de esta parada; vacía = toda la serie (o una película). */
    val seasons: List<Int>,
    val episodeFrom: Int?,
    /** null con [episodeFrom] = «de este episodio en adelante». */
    val episodeTo: Int?,
    val introduces: List<FranchiseCharacter>,
    val poster: String? = null,
    val backdrop: String? = null,
) {
    /** Cada id con el que la app pudo guardar este título. */
    val ids: List<String> = listOfNotNull(imdb, tmdb?.let { "tmdb:$it" })

    val contentId: String get() = ids.first()
    val contentType: String get() = if (tv) "series" else "movie"

    val isCrossover: Boolean get() = tv && episodeFrom != null && episodeTo == episodeFrom && ':' in title

    /** «T3 E1–7», «T1–6», «Especial»; null para una película o una serie completa. */
    val partLabel: String?
        get() {
            if (!tv || seasons.isEmpty()) return null
            if (seasons == listOf(0)) return if (episodeFrom != null && episodeTo == episodeFrom) "Especial" else "Especiales"
            val from = episodeFrom ?: return seasons.ranges("T")
            return "T${seasons.first()} E$from" + when (episodeTo) {
                null -> "+"
                from -> ""
                else -> "–$episodeTo"
            }
        }

    fun matches(ids: Set<String>): Boolean = ids.isNotEmpty() && this.ids.any { it.lowercase() in ids }
}

@Immutable
data class FranchiseCharacter(val name: String, val actor: String, val image: String?)

/** El título al que va la saga. Ya estrenado es otra parada del camino. */
@Immutable
data class FranchiseFinale(
    val title: String,
    val releaseDate: String,
    val streaming: Boolean,
    val backdrop: String?,
    val introduces: List<FranchiseCharacter>,
    val tmdb: Int?,
    val imdb: String?,
    val tv: Boolean,
) {
    val character: FranchiseCharacter? get() = introduces.firstOrNull()

    val node: FranchiseNode? = if (tmdb == null && imdb == null) null else FranchiseNode(
        key = FINALE_KEY, tmdb = tmdb, imdb = imdb, tv = tv, title = title, year = releaseDate.take(4).toIntOrNull() ?: 0, group = "",
        seasons = emptyList(), episodeFrom = null, episodeTo = null, introduces = introduces,
    )

    companion object {
        const val FINALE_KEY = "finale:"
    }
}

internal fun List<Int>.ranges(prefix: String = ""): String =
    if (size > 2 && last() - first() == size - 1) "$prefix${first()}–${last()}" else joinToString(", ") { "$prefix$it" }

// ───────────── leer los packs ─────────────

/** Lee y revisa los packs. Cualquier cosa inesperada deja fuera el pack completo. */
object FranchisePackParser {
    const val DEFAULT_EMBLEM = "mask"
    private const val DEFAULT_ACCENT = 0xFFE62429
    private const val MAX_NODES = 600
    val slug = Regex("[a-z0-9-]{1,80}")
    private val imdbId = Regex("tt\\d{7,10}")
    private val hex = Regex("#[0-9a-fA-F]{6}")
    private val tmdbImage = Regex("[A-Za-z0-9]{10,64}\\.(jpg|png)")
    private val date = Regex("\\d{4}-\\d\\d-\\d\\d")
    private val knownImdb = mapOf(1003596 to "tt21357150")
    val categories = listOf("superheroes", "sci-fi", "fantasy", "horror", "other")

    fun parse(o: JsonObject): FranchisePack? = runCatching {
        val id = o.str("id")
        require(slug.matches(id))
        val nodes = o.arr("nodes").map { node(it.jsonObject) }
        require(nodes.size in 1..MAX_NODES)
        val keys = nodes.mapTo(HashSet()) { it.key }
        require(keys.size == nodes.size)
        val routesJson = o["routes"]!!.jsonObject
        val order = (o["routeOrder"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty()
        val routeIds = (order.filter { it in routesJson } + routesJson.keys.filter { it !in order })
        val routes = routeIds.map { routeId ->
            require(slug.matches(routeId))
            val r = routesJson[routeId]!!.jsonObject
            val list = r.arr("keys").map { it.jsonPrimitive.content }.distinct()
            require(list.isNotEmpty() && list.all { it in keys })
            FranchiseRoute(routeId, r.text("name"), list)
        }
        require(routes.isNotEmpty())
        val theme = o["theme"] as? JsonObject
        val accent = theme?.optStr("accent").orEmpty()
        require(accent.isEmpty() || hex.matches(accent))
        val emblem = theme?.optStr("emblem").orEmpty().ifEmpty { DEFAULT_EMBLEM }
        require(slug.matches(emblem))
        val name = o.text("name")
        FranchisePack(
            id = id,
            name = name,
            shortName = o.optStr("shortName").ifBlank { name },
            category = o.optStr("category").takeIf { it in categories } ?: "other",
            popularity = o.optInt("popularity"),
            accent = if (accent.isEmpty()) DEFAULT_ACCENT else 0xFF000000 or accent.drop(1).toLong(16),
            emblem = emblem,
            nodes = nodes,
            routes = routes,
            finale = (o["finale"] as? JsonObject)?.let(::finale),
        )
    }.getOrNull()

    private fun node(o: JsonObject): FranchiseNode {
        val key = o.str("key").also { require(slug.matches(it)) }
        val type = o.str("type").also { require(it == "movie" || it == "tv") }
        val imdb = o.optStr("imdb").ifEmpty { null }?.also { require(imdbId.matches(it)) }
        val tmdb = o.optInt("tmdb").takeIf { it > 0 }
        require(imdb != null || tmdb != null)
        val range = o["episodeRange"] as? JsonObject
        val from = range?.let { it["from"]!!.jsonPrimitive.intOrNull!! }
        val to = range?.get("to")?.takeIf { it !is JsonNull }?.jsonPrimitive?.intOrNull
        require(from == null || from > 0 && (to == null || to >= from))
        return FranchiseNode(
            key = key,
            tmdb = tmdb,
            imdb = imdb,
            tv = type == "tv",
            title = o.text("title"),
            year = o["year"]!!.jsonPrimitive.intOrNull!!,
            group = o.optStr("group"),
            seasons = (o["seasons"] as? JsonArray)?.map { it.jsonPrimitive.intOrNull!! }.orEmpty()
                .also { s -> require(s.all { it >= 0 }) }.distinct().sorted(),
            episodeFrom = from,
            episodeTo = to,
            introduces = (o["introduces"] as? JsonArray)?.map { character(it.jsonObject) }.orEmpty(),
        )
    }

    private fun character(o: JsonObject) = FranchiseCharacter(o.text("name"), o.optStr("actor"), image(o.optStr("image")))

    private fun finale(o: JsonObject): FranchiseFinale {
        val day = o.str("releaseDate").also { require(date.matches(it)) }
        val tmdb = o.optInt("tmdb").takeIf { it > 0 }
        return FranchiseFinale(
            title = o.text("title"),
            releaseDate = day,
            streaming = (o["streaming"] as? JsonPrimitive)?.booleanOrNull ?: false,
            backdrop = image(o.optStr("backdrop")),
            introduces = (o["introduces"] as? JsonArray)?.map { character(it.jsonObject) }.orEmpty(),
            tmdb = tmdb,
            imdb = o.optStr("imdb").ifEmpty { null }?.also { require(imdbId.matches(it)) } ?: knownImdb[tmdb],
            tv = o.optStr("type") == "tv",
        )
    }

    private fun image(name: String): String? = name.ifEmpty { null }?.also { require(tmdbImage.matches(it)) }
    private fun JsonObject.str(key: String): String = this[key]!!.jsonPrimitive.content
    private fun JsonObject.text(key: String): String = str(key).also { require(it.isNotBlank() && it.length <= 200) }
    private fun JsonObject.arr(key: String): JsonArray = this[key]!!.jsonArray
}

internal fun JsonObject.optStr(key: String): String = (this[key] as? JsonPrimitive)?.contentOrNull.orEmpty()
internal fun JsonObject.optInt(key: String): Int = (this[key] as? JsonPrimitive)?.intOrNull ?: 0

// ───────────── lo visto ─────────────

enum class StopStatus { WATCHED, IN_PROGRESS, NOT_STARTED }

@Immutable
data class SagaEpisode(val season: Int, val episode: Int)

/** Lo que ha visto el perfil. Los ids van en minúsculas. */
@Immutable
data class WatchedSnapshot(
    val movies: Set<String> = emptySet(),
    val startedMovies: Map<String, Float> = emptyMap(),
    val episodes: Map<String, Set<SagaEpisode>> = emptyMap(),
    val startedEpisodes: Map<String, Set<SagaEpisode>> = emptyMap(),
) {
    fun idsOf(node: FranchiseNode): Set<String> = node.ids.mapTo(HashSet()) { it.lowercase() }
}

/** Un título del camino y cómo va este perfil con él. */
@Immutable
data class FranchiseStop(
    val node: FranchiseNode,
    val status: StopStatus,
    val watchedEpisodes: Int = 0,
    val totalEpisodes: Int? = null,
    val fraction: Float = 0f,
    val season: Int? = null,
    val episode: Int? = null,
) {
    val isWatched: Boolean get() = status == StopStatus.WATCHED
    val episodeLabel: String? get() = if (season != null && episode != null) "T$season E$episode" else null
}

object FranchiseProgress {
    fun resolve(node: FranchiseNode, watched: WatchedSnapshot, counts: Map<Int, Int>? = null): FranchiseStop {
        val ids = watched.idsOf(node)
        if (!node.tv) {
            if (ids.any { it in watched.movies }) return FranchiseStop(node, StopStatus.WATCHED)
            ids.firstNotNullOfOrNull { watched.startedMovies[it] }
                ?.let { return FranchiseStop(node, StopStatus.IN_PROGRESS, fraction = it) }
            return FranchiseStop(node, StopStatus.NOT_STARTED)
        }
        val seen = ids.flatMapTo(HashSet()) { id -> watched.episodes[id].orEmpty().filter { covers(node, it) } }
        val started = ids.any { id -> watched.startedEpisodes[id].orEmpty().any { covers(node, it) } }
        val from = node.episodeFrom ?: 1
        val seasons = node.seasons.ifEmpty { counts?.keys?.filter { it > 0 }?.sorted().orEmpty() }
        val total = when {
            node.episodeTo != null -> node.episodeTo - from + 1
            seasons.isNotEmpty() && counts != null && seasons.all { (counts[it] ?: 0) > 0 } ->
                (seasons.sumOf { counts.getValue(it) } - (from - 1)).coerceAtLeast(1)
            else -> null
        }
        val done = total != null && seen.size >= total
        val at = if (done) SagaEpisode(seasons.firstOrNull() ?: 1, from) else firstUnseen(node, seasons, counts, seen)
        val status = when {
            done -> StopStatus.WATCHED
            seen.isNotEmpty() || started -> StopStatus.IN_PROGRESS
            else -> StopStatus.NOT_STARTED
        }
        return FranchiseStop(
            node, status,
            watchedEpisodes = if (total != null) seen.size.coerceAtMost(total) else seen.size,
            totalEpisodes = total,
            fraction = if (total != null) seen.size.toFloat() / total else if (seen.isEmpty()) 0.05f else 0.4f,
            season = at.season,
            episode = at.episode,
        )
    }

    /** La que sigue: una ya empezada o, si no, la primera sin ver. */
    fun nextUp(stops: List<FranchiseStop>): FranchiseStop? =
        stops.firstOrNull { it.status == StopStatus.IN_PROGRESS } ?: stops.firstOrNull { it.status != StopStatus.WATCHED }

    private fun covers(node: FranchiseNode, at: SagaEpisode): Boolean {
        if (if (node.seasons.isEmpty()) at.season < 1 else at.season !in node.seasons) return false
        if (node.episodeFrom != null && at.season == (node.seasons.firstOrNull() ?: 1) && at.episode < node.episodeFrom) return false
        return node.episodeTo == null || at.episode <= node.episodeTo
    }

    private fun firstUnseen(node: FranchiseNode, seasons: List<Int>, counts: Map<Int, Int>?, seen: Set<SagaEpisode>): SagaEpisode {
        val from = node.episodeFrom ?: 1
        val list = seasons.ifEmpty { seen.map { it.season }.distinct().sorted().ifEmpty { listOf(1) } }
        list.forEachIndexed { i, s ->
            val first = if (i == 0) from else 1
            val last = node.episodeTo ?: counts?.get(s)
                ?: if (list.drop(i + 1).any { later -> seen.any { it.season == later } }) seen.filter { it.season == s }.maxOfOrNull { it.episode } ?: first else Int.MAX_VALUE
            var e = first
            while (e <= last) {
                if (SagaEpisode(s, e) !in seen) return SagaEpisode(s, e)
                e++
            }
        }
        return SagaEpisode(list.first(), from)
    }
}

// ───────────── el estado con el que se dibuja ─────────────

/** Una saga como se ve en una fila: su ruta, sus paradas y cuántas van vistas. */
@Immutable
data class SagaCover(val pack: FranchisePack, val route: FranchiseRoute, val stops: List<FranchiseStop>, val watched: Int) {
    val inProgress: Boolean = watched < stops.size && (watched > 0 || stops.any { it.status == StopStatus.IN_PROGRESS })
    val next: FranchiseStop? = FranchiseProgress.nextUp(stops)
    val part: Float get() = if (stops.isEmpty()) 0f else watched.toFloat() / stops.size
}

@Immutable
data class SagaState(
    val packs: List<FranchisePack>,
    val routeChoices: Map<String, String>,
    val watched: WatchedSnapshot,
    val counts: Map<String, Map<Int, Int>>,
) {
    fun pack(id: String): FranchisePack? = packs.firstOrNull { it.id == id }
    fun route(p: FranchisePack): FranchiseRoute = p.route(routeChoices[p.id])
    fun stops(p: FranchisePack, r: FranchiseRoute = route(p)): List<FranchiseStop> =
        p.nodesOf(r).map { FranchiseProgress.resolve(it, watched, counts[it.contentId]) }

    fun cover(p: FranchisePack): SagaCover {
        val r = route(p)
        val s = stops(p, r)
        return SagaCover(p, r, s, s.count { it.isWatched })
    }

    /** Las que vas viendo primero, luego las de la app por popularidad y al final las de TMDB. */
    fun covers(): List<SagaCover> = packs.map(::cover).sortedWith(
        compareByDescending<SagaCover> { it.inProgress }.thenBy { it.pack.origin.ordinal }.thenByDescending { it.pack.popularity },
    )
}

/** La portada «Saga - X» al final de una ficha y lo que abre. */
@Immutable
class SagaForDetails(
    val name: String,
    val count: String,
    val years: String?,
    val backdrop: String?,
    val pack: FranchisePack,
    val isNew: Boolean,
    /** Los ids con que se reconoce este título en el camino (en minúsculas). */
    val here: Set<String>,
)

// ───────────── palabras y fechas ─────────────

object SagaText {
    fun titles(n: Int) = if (n == 1) "1 título" else "$n títulos"
    fun routes(n: Int) = if (n == 1) "1 ruta" else "$n rutas"
    fun progressLine(c: SagaCover): String = if (c.watched > 0) "${c.watched} de ${c.stops.size} vistos" else titles(c.stops.size)

    /** Las palabras de Doomsday que vienen en inglés, en español. */
    fun spanish(name: String): String = when (name) {
        "Release order" -> "Orden de estreno"
        "Story order" -> "Orden de la historia"
        "Chronological" -> "Cronológico"
        "Timeline" -> "Línea de tiempo"
        "In-universe" -> "Dentro de la historia"
        "Broadcast order", "Air order" -> "Orden de emisión"
        "Main series only" -> "Solo la serie principal"
        "Just the crossovers" -> "Solo los crossovers"
        "The film saga" -> "Las películas"
        "The five films" -> "Las cinco películas"
        "Batman only" -> "Solo Batman"
        "Machete order" -> "Orden Machete"
        else -> name
    }

    fun status(s: StopStatus): String? = when (s) {
        StopStatus.WATCHED -> "Visto"
        StopStatus.IN_PROGRESS -> "Viendo"
        StopStatus.NOT_STARTED -> null
    }

    fun part(n: FranchiseNode): String? = n.partLabel ?: if (n.tv) "Serie" else null

    fun progress(s: FranchiseStop): String? =
        if (s.status == StopStatus.IN_PROGRESS && s.totalEpisodes != null && s.watchedEpisodes > 0) "${s.watchedEpisodes} de ${s.totalEpisodes} vistos"
        else status(s.status)

    fun continueLabel(next: FranchiseStop?): String = next?.episodeLabel?.let { "Continuar ruta · $it" } ?: "Continuar ruta"

    /** Sin acentos, en minúsculas y con solo letras y números separados por un espacio. */
    fun normalized(t: String): String {
        val sb = StringBuilder(t.length)
        for (ch in t.lowercase()) sb.append(accents[ch] ?: ch)
        return sb.toString().replace(Regex("[^a-z0-9]+"), " ").trim()
    }

    private val accents: Map<Char, Char> = buildMap {
        "áàäâãåā".forEach { put(it, 'a') }
        "éèëêē".forEach { put(it, 'e') }
        "íìïîī".forEach { put(it, 'i') }
        "óòöôõøō".forEach { put(it, 'o') }
        "úùüûū".forEach { put(it, 'u') }
        put('ñ', 'n'); put('ç', 'c'); put('ý', 'y'); put('ÿ', 'y')
    }
}

object SagaDates {
    private val months = listOf("enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre")

    fun nowMs(): Long = WatchedClock.nowEpochMs()

    /** «2026-12-31» de hoy (UTC). */
    fun today(): String = ymd(nowMs() / 86_400_000L)

    fun ymd(epochDay: Long): String {
        val (y, m, d) = civil(epochDay)
        return "${y.toString().padStart(4, '0')}-${m.toString().padStart(2, '0')}-${d.toString().padStart(2, '0')}"
    }

    /** Días desde 1970-01-01 de una fecha «yyyy-MM-dd». */
    fun epochDay(s: String): Long? {
        val p = s.split('-')
        if (p.size != 3) return null
        val y = p[0].toLongOrNull() ?: return null
        val m = p[1].toLongOrNull() ?: return null
        val d = p[2].toLongOrNull() ?: return null
        val yy = if (m <= 2) y - 1 else y
        val era = (if (yy >= 0) yy else yy - 399) / 400
        val yoe = yy - era * 400
        val doy = (153 * (if (m > 2) m - 3 else m + 9) + 2) / 5 + d - 1
        val doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    private fun civil(days: Long): Triple<Long, Long, Long> {
        val z = days + 719468
        val era = (if (z >= 0) z else z - 146096) / 146097
        val doe = z - era * 146097
        val yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        val doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        val mp = (5 * doy + 2) / 153
        val d = doy - (153 * mp + 2) / 5 + 1
        val m = if (mp < 10) mp + 3 else mp - 9
        return Triple(yoe + era * 400 + if (m <= 2) 1 else 0, m, d)
    }

    /** «4 de mayo de 2027». */
    fun long(s: String): String? {
        val p = s.split('-').mapNotNull { it.toIntOrNull() }
        if (p.size != 3 || p[1] !in 1..12) return null
        return "${p[2]} de ${months[p[1] - 1]} de ${p[0]}"
    }

    fun daysUntil(s: String): Int? = epochDay(s)?.let { (it - nowMs() / 86_400_000L).toInt() }
}
