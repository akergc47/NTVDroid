package com.nuvio.app.features.sagas

import com.nuvio.app.features.addons.httpGetText
import com.nuvio.app.features.addons.httpGetTextWithHeaders
import com.nuvio.app.features.details.MetaDetails
import com.nuvio.app.features.home.MetaPreview
import com.nuvio.app.features.profiles.ProfileRepository
import com.nuvio.app.features.tmdb.TmdbSettingsRepository
import com.nuvio.app.features.watched.WatchedRepository
import com.nuvio.app.features.watchprogress.WatchProgressRepository
import io.ktor.http.encodeURLParameter
import kotlinx.atomicfu.locks.SynchronizedObject
import kotlinx.atomicfu.locks.synchronized
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import nuvio.composeapp.generated.resources.Res
import org.jetbrains.compose.resources.ExperimentalResourceApi

/** Ajustes › Inicio › Sagas. */
@Serializable
data class SagaSettings(
    /** La fila «Sagas» en el Inicio, después de Continuar viendo. */
    val homeRow: Boolean = true,
    /** Las portadas «Saga - X» en Buscar. */
    val search: Boolean = true,
    /** La portada «Saga - X» al final de la ficha. */
    val details: Boolean = true,
    /** Más sagas de películas con las colecciones de TMDB. */
    val tmdb: Boolean = true,
    /** Las paradas a las que aún no llegas, en gris con candado. */
    val lockedStops: Boolean = true,
)

/** Lo que pide abrir un mapa: la saga y, abierto desde una ficha, los ids de ese título. */
@Serializable
data class SagaMapRequest(val packId: String, val here: List<String> = emptyList())

/**
 * Las sagas y lo que se guarda de ellas. Lo visto solo cuenta desde la primera vez que se abre esto en cada perfil:
 * cada saga empieza en blanco y se va marcando desde que empiezas a verla.
 */
@OptIn(FlowPreview::class)
object SagaCatalog {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val json = Json { ignoreUnknownKeys = true }

    /** Las sagas de películas que se buscan en las colecciones de TMDB (con clave). */
    private val moreSagas = listOf(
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
    )

    private val _settings = MutableStateFlow(loadSettings())
    val settings: StateFlow<SagaSettings> = _settings.asStateFlow()

    private val appPacks = MutableStateFlow<List<FranchisePack>?>(null)
    private val tmdbPacks = MutableStateFlow<List<FranchisePack>>(emptyList())
    private val searchedPacks = MutableStateFlow<List<FranchisePack>>(emptyList())
    private val routeChoices = MutableStateFlow<Map<String, String>>(emptyMap())
    private val startedAt = MutableStateFlow(Long.MAX_VALUE)
    private val counts = MutableStateFlow<Map<String, Map<Int, Int>>>(emptyMap())
    private val watched = MutableStateFlow(WatchedSnapshot())

    /** Foto de cada actor (por [faceKey]); vacía cuando se buscó y no hay. */
    private val _faces = MutableStateFlow<Map<String, String>>(emptyMap())
    val faces: StateFlow<Map<String, String>> = _faces.asStateFlow()

    /** El id de TMDB de cada actor (por [faceKey]), para abrir su pantalla. */
    private val _faceIds = MutableStateFlow<Map<String, Int>>(emptyMap())
    val faceIds: StateFlow<Map<String, Int>> = _faceIds.asStateFlow()

    private val allPacks = combine(appPacks, tmdbPacks, searchedPacks, _settings) { app, tmdb, searched, s ->
        app?.let { (it + (if (s.tmdb) tmdb else emptyList()) + searched).distinctBy { p -> p.id } }
    }

    /** Todo con lo que se dibujan las sagas; null mientras no se leen las de la app. */
    val state: StateFlow<SagaState?> = combine(allPacks, routeChoices, watched, counts) { packs, routes, w, c ->
        packs?.let { SagaState(it, routes, w, c) }
    }.stateIn(scope, SharingStarted.Eagerly, null)

    private var started = false
    private var loadedProfile: Int? = null
    private val requested = HashSet<String>()
    private val searching = HashSet<String>()
    private val lock = Mutex()
    private val sets = SynchronizedObject()
    private var buildingTmdb = false

    fun start() {
        if (started) {
            reloadProfileIfNeeded()
            return
        }
        started = true
        WatchedRepository.ensureLoaded()
        WatchProgressRepository.ensureLoaded()
        reloadProfileIfNeeded()
        scope.launch {
            combine(WatchedRepository.uiState, WatchProgressRepository.uiState, startedAt) { _, _, _ -> Unit }
                .debounce(300)
                .collect { refreshWatched() }
        }
        scope.launch {
            appPacks.value = readBundledPacks()
            delay(4_000)
            buildTmdbPacks()
        }
    }

    // ───────────── las de la app ─────────────

    @OptIn(ExperimentalResourceApi::class)
    private suspend fun readBundledPacks(): List<FranchisePack> {
        val list = ArrayList<FranchisePack>()
        for (name in listOf("packs.json", "sagas-propias.json")) runCatching {
            val text = Res.readBytes("files/sagas/$name").decodeToString()
            val packs = json.parseToJsonElement(text).jsonObject["packs"]!!.jsonArray
            for (e in packs) FranchisePackParser.parse(e.jsonObject)?.let { p -> if (list.none { it.id == p.id }) list += p }
        }
        return list
    }

    // ───────────── lo guardado ─────────────

    private fun loadSettings(): SagaSettings =
        SagaStorage.load("ajustes")?.let { runCatching { json.decodeFromString<SagaSettings>(it) }.getOrNull() } ?: SagaSettings()

    fun updateSettings(transform: (SagaSettings) -> SagaSettings) {
        val next = transform(_settings.value)
        _settings.value = next
        SagaStorage.save("ajustes", json.encodeToString(SagaSettings.serializer(), next))
        if (next.tmdb && tmdbPacks.value.isEmpty()) scope.launch { buildTmdbPacks() }
    }

    private fun profileKey(): String = "perfil_${ProfileRepository.activeProfileId}"

    private fun reloadProfileIfNeeded() {
        val profile = ProfileRepository.activeProfileId
        if (loadedProfile == profile) return
        loadedProfile = profile
        val o = SagaStorage.load(profileKey())?.let { runCatching { json.parseToJsonElement(it).jsonObject }.getOrNull() }
        val since = (o?.get("inicio") as? JsonPrimitive)?.longOrNull?.takeIf { it > 0 }
        startedAt.value = since ?: SagaDates.nowMs()
        routeChoices.value = (o?.get("rutas") as? JsonObject)?.mapValues { it.value.jsonPrimitive.content }.orEmpty()
        if (since == null) saveState()
        if (counts.value.isEmpty()) {
            SagaStorage.load("conteos")?.let { text ->
                runCatching {
                    counts.value = json.parseToJsonElement(text).jsonObject.mapValues { (_, v) ->
                        v.jsonObject.entries.mapNotNull { (k, n) -> k.toIntOrNull()?.let { it to n.jsonPrimitive.intOrNull!! } }.toMap()
                    }
                }
            }
            SagaStorage.load("caras")?.let { text ->
                runCatching { _faces.value = json.parseToJsonElement(text).jsonObject.mapValues { it.value.jsonPrimitive.content } }
            }
            SagaStorage.load("caras_ids")?.let { text ->
                runCatching { _faceIds.value = json.parseToJsonElement(text).jsonObject.mapValues { it.value.jsonPrimitive.intOrNull ?: 0 }.filterValues { it > 0 } }
            }
        }
    }

    private fun saveState() {
        val o = buildJsonObject {
            put("inicio", startedAt.value)
            put("rutas", JsonObject(routeChoices.value.mapValues { JsonPrimitive(it.value) }))
        }
        SagaStorage.save(profileKey(), o.toString())
    }

    fun chooseRoute(pack: String, route: String) {
        routeChoices.value = routeChoices.value + (pack to route)
        saveState()
    }

    /** Ajustes › Sagas › Empezar de nuevo: todo en blanco desde ahora, en este perfil. */
    fun resetProgress() {
        startedAt.value = SagaDates.nowMs()
        routeChoices.value = emptyMap()
        saveState()
        refreshWatched()
    }

    /** Ajustes › Sagas › Borrar lo guardado: las colecciones de TMDB, los conteos y las caras. */
    fun clearCaches() {
        listOf("tmdb", "conteos", "caras", "caras_ids").forEach(SagaStorage::remove)
        tmdbPacks.value = emptyList()
        searchedPacks.value = emptyList()
        counts.value = emptyMap()
        _faces.value = emptyMap()
        _faceIds.value = emptyMap()
        synchronized(sets) { requested.clear() }
        synchronized(sets) { searching.clear() }
        scope.launch { buildTmdbPacks() }
    }

    // ───────────── lo visto ─────────────

    /** Lo visto desde [startedAt], como lo pide el cálculo de cada parada. */
    fun refreshWatched() {
        reloadProfileIfNeeded()
        val since = startedAt.value
        val movies = HashSet<String>()
        val startedMovies = HashMap<String, Float>()
        val episodes = HashMap<String, MutableSet<SagaEpisode>>()
        val startedEpisodes = HashMap<String, MutableSet<SagaEpisode>>()
        for (item in WatchedRepository.uiState.value.items) {
            if (item.markedAtEpochMs < since) continue
            val id = item.id.lowercase()
            val s = item.season
            val e = item.episode
            if (s != null && e != null) episodes.getOrPut(id) { HashSet() } += SagaEpisode(s, e)
            else if (!isSeries(item.type)) movies += id
        }
        for (entry in WatchProgressRepository.uiState.value.entries) {
            if (entry.lastUpdatedEpochMs < since) continue
            val id = entry.parentMetaId.lowercase()
            val s = entry.seasonNumber
            val e = entry.episodeNumber
            val fraction = entry.progressFraction
            val done = entry.isEffectivelyCompleted
            if (s != null && e != null) {
                if (done) episodes.getOrPut(id) { HashSet() } += SagaEpisode(s, e)
                else if (fraction > 0.01f || entry.lastPositionMs > 30_000) startedEpisodes.getOrPut(id) { HashSet() } += SagaEpisode(s, e)
            } else if (!isSeries(entry.parentMetaType)) {
                if (done) movies += id
                else if (fraction > 0.01f) startedMovies[id] = maxOf(startedMovies[id] ?: 0f, fraction)
            }
        }
        val snapshot = WatchedSnapshot(movies, startedMovies - movies, episodes, startedEpisodes)
        if (snapshot != watched.value) watched.value = snapshot
        state.value?.let(::requestCounts)
    }

    private fun isSeries(type: String): Boolean = type.lowercase() in setOf("series", "tv", "show", "anime")

    // ───────────── TMDB, con la clave de tu cuenta ─────────────

    private val apiKey: String? get() = TmdbSettingsRepository.snapshot().apiKey.trim().takeIf { it.isNotEmpty() }
    val hasTmdb: Boolean get() = apiKey != null
    private val language: String get() = TmdbSettingsRepository.snapshot().language.ifBlank { "es-MX" }

    /** Una consulta a TMDB con la clave de la cuenta: la de v3 va en la dirección; un token de v4 (largo) va en el encabezado. */
    internal suspend fun tmdbJson(path: String, query: Map<String, String> = emptyMap()): JsonObject? {
        val key = apiKey ?: return null
        val bearer = key.length > 40
        val all = if (bearer) query else mapOf("api_key" to key) + query
        val q = all.entries.joinToString("&") { (k, v) -> "$k=${v.encodeURLParameter()}" }
        val url = "https://api.themoviedb.org/3/$path" + if (q.isEmpty()) "" else "?$q"
        return runCatching {
            val text = if (bearer) httpGetTextWithHeaders(url, mapOf("Authorization" to "Bearer $key", "Accept" to "application/json")) else httpGetText(url)
            json.parseToJsonElement(text).jsonObject
        }.getOrNull()
    }

    internal val tmdbLanguage: String get() = language

    /** Episodios por temporada de las series que ya empezaste y de las que hace falta saberlo. */
    fun requestCounts(state: SagaState) {
        val missing = ArrayList<Pair<String, Int>>()
        for (p in state.packs) for (n in p.nodes) {
            if (!n.tv || n.episodeTo != null || n.contentId in counts.value) continue
            val tmdb = n.tmdb ?: continue
            val ids = state.watched.idsOf(n)
            val touched = ids.any { state.watched.episodes[it].orEmpty().isNotEmpty() || state.watched.startedEpisodes[it].orEmpty().isNotEmpty() }
            if (!touched || !synchronized(sets) { requested.add("c:${n.contentId}") }) continue
            missing += n.contentId to tmdb
        }
        if (missing.isEmpty()) return
        scope.launch {
            for ((id, tmdb) in missing) {
                val o = tmdbJson("tv/$tmdb") ?: continue
                val map = (o["seasons"] as? JsonArray).orEmpty().mapNotNull { s ->
                    val so = s.jsonObject
                    val n = so.optInt("season_number")
                    val c = so.optInt("episode_count")
                    if (n > 0 && c > 0) n to c else null
                }.toMap()
                if (map.isNotEmpty()) counts.value = counts.value + (id to map)
            }
            val o = JsonObject(counts.value.mapValues { (_, m) -> JsonObject(m.entries.associate { it.key.toString() to JsonPrimitive(it.value) }) })
            SagaStorage.save("conteos", o.toString())
        }
    }

    fun faceKey(actor: String): String = actor.trim().lowercase()

    /** Las fotos de quienes presentan estas paradas, del reparto de TMDB (con la clave de tu cuenta). */
    fun requestFaces(nodes: List<FranchiseNode>) {
        if (!hasTmdb) return
        val faces = _faces.value
        val missing = nodes.filter { it.tmdb != null }.distinctBy { it.contentId }.filter { n ->
            n.introduces.any { it.actor.isNotBlank() && (faceKey(it.actor) !in faces || faceKey(it.actor) !in _faceIds.value) } &&
                synchronized(sets) { requested.add("r:${n.contentId}") }
        }
        if (missing.isEmpty()) return
        scope.launch {
            lock.withLock {
                for (n in missing) {
                    val path = if (n.tv) "tv/${n.tmdb}/aggregate_credits" else "movie/${n.tmdb}/credits"
                    val o = tmdbJson(path)
                    if (o == null) {
                        // sin respuesta: se vuelve a pedir la próxima vez que se vea
                        synchronized(sets) { requested.remove("r:${n.contentId}") }
                        continue
                    }
                    val photos = HashMap<String, String>()
                    val ids = HashMap<String, Int>()
                    (o["cast"] as? JsonArray).orEmpty().forEach { c ->
                        val co = c.jsonObject
                        val name = co.optStr("name")
                        if (name.isBlank()) return@forEach
                        val k = faceKey(name)
                        co.optStr("profile_path").takeIf { it.isNotBlank() }?.let { photos[k] = "https://image.tmdb.org/t/p/w185$it" }
                        co.optInt("id").takeIf { it > 0 }?.let { ids[k] = it }
                    }
                    val nextFaces = _faces.value.toMutableMap()
                    val nextIds = _faceIds.value.toMutableMap()
                    n.introduces.forEach { c ->
                        val k = faceKey(c.actor)
                        if (nextFaces[k].isNullOrEmpty()) nextFaces[k] = photos[k].orEmpty()
                        ids[k]?.let { nextIds[k] = it }
                    }
                    _faces.value = nextFaces
                    _faceIds.value = nextIds
                }
                SagaStorage.save("caras", JsonObject(_faces.value.filterValues { it.isNotEmpty() }.mapValues { JsonPrimitive(it.value) }).toString())
                SagaStorage.save("caras_ids", JsonObject(_faceIds.value.mapValues { JsonPrimitive(it.value) }).toString())
            }
        }
    }

    /** El id de TMDB de una persona por su nombre (la primera que encuentre TMDB). */
    suspend fun findPerson(name: String): Int? {
        _faceIds.value[faceKey(name)]?.let { return it }
        val o = tmdbJson("search/person", mapOf("query" to name, "language" to language)) ?: return null
        val id = (o["results"] as? JsonArray)?.firstOrNull()?.jsonObject?.optInt("id")?.takeIf { it > 0 } ?: return null
        _faceIds.value = _faceIds.value + (faceKey(name) to id)
        return id
    }

    private data class TmdbCollection(val id: Int, val name: String, val poster: String?, val backdrop: String?)

    private fun img(p: String, size: String): String = if (p.isBlank()) "" else "https://image.tmdb.org/t/p/$size$p"

    private suspend fun searchCollection(name: String): TmdbCollection? {
        val o = tmdbJson("search/collection", mapOf("query" to name, "language" to language)) ?: return null
        val first = (o["results"] as? JsonArray)?.firstOrNull()?.jsonObject ?: return null
        val id = first.optInt("id").takeIf { it > 0 } ?: return null
        return TmdbCollection(id, first.optStr("name").ifBlank { name }, img(first.optStr("poster_path"), "w500").ifBlank { null }, img(first.optStr("backdrop_path"), "w1280").ifBlank { null })
    }

    /** Las películas de la colección, de la más vieja a la más nueva. */
    private suspend fun collectionParts(id: Int): JsonArray? {
        val o = tmdbJson("collection/$id", mapOf("language" to language)) ?: return null
        val parts = (o["parts"] as? JsonArray) ?: return null
        return JsonArray(
            parts.map { it.jsonObject }
                .sortedBy { it.optStr("release_date").ifBlank { "9999" } }
                .filter { it.optInt("id") > 0 }
                .map { t ->
                    buildJsonObject {
                        put("id", "tmdb:${t.optInt("id")}")
                        put("nombre", t.optStr("title"))
                        put("anio", t.optStr("release_date"))
                        put("poster", img(t.optStr("poster_path"), "w500"))
                        put("fondo", img(t.optStr("backdrop_path"), "w1280"))
                    }
                },
        )
    }

    private val accents = listOf(0xFFE5A100, 0xFF3FA7D6, 0xFFE4572E, 0xFF8E6CEF, 0xFF29BF8A, 0xFFE23E8A, 0xFF5B8DEF, 0xFFD9822B)
    private val emblems = listOf("popcorn", "clapperboard", "drama-masks", "crystal-ball", "treasure-map", "hourglass")

    private fun stableHash(s: String): Int {
        var h = 5381u
        for (b in s.encodeToByteArray()) h = (h shl 5) + h + b.toUByte().toUInt()
        return (h and 0x7FFFFFFFu).toInt()
    }

    /** «Rambo - Colección», «Colección Rambo», «Rambo Collection» → «Rambo». */
    fun collectionName(raw: String?): String? {
        var t = raw?.trim() ?: return null
        for (suffix in listOf(" - Colección", " (Colección)", " Collection", " - Collection", " - Coleccion", " (Collection)")) if (t.endsWith(suffix)) t = t.dropLast(suffix.length)
        for (prefix in listOf("Colección ", "Coleccion ")) if (t.startsWith(prefix)) t = t.drop(prefix.length)
        return t.trim().ifBlank { null }
    }

    /** [packId]: para una colección de la que no se sabe su id (la de una ficha); si no, «tmdb-» y su id. */
    private fun packFromTmdb(e: JsonObject, order: Int, packId: String? = null): FranchisePack? {
        val id = e.optInt("id").takeIf { it > 0 } ?: packId?.let(::stableHash) ?: return null
        val name = collectionName(e.optStr("nombre")) ?: return null
        val parts = (e["partes"] as? JsonArray) ?: return null
        val nodes = parts.mapIndexedNotNull { k, el ->
            val t = el.jsonObject
            val raw = t.optStr("id")
            val tid = raw.removePrefix("tmdb:").toIntOrNull()
            val year = t.optStr("anio").take(4).toIntOrNull() ?: return@mapIndexedNotNull null
            val title = t.optStr("nombre")
            val imdb = raw.takeIf { it.startsWith("tt") }
            if (title.isBlank() || (tid == null && imdb == null)) return@mapIndexedNotNull null
            FranchiseNode(
                key = "p${tid ?: k}", tmdb = tid, imdb = imdb, tv = false, title = title, year = year, group = name,
                seasons = emptyList(), episodeFrom = null, episodeTo = null, introduces = emptyList(),
                poster = t.optStr("poster").ifBlank { null }, backdrop = t.optStr("fondo").ifBlank { null },
            )
        }.distinctBy { it.key }
        if (nodes.size < 2) return null
        return FranchisePack(
            id = packId ?: "tmdb-$id", name = name, shortName = name, category = "other", popularity = 40 - order / 4,
            accent = accents[id % accents.size], emblem = emblems[id % emblems.size], nodes = nodes,
            routes = listOf(FranchiseRoute("release", "Release order", nodes.map { it.key })), finale = null,
            origin = SagaOrigin.Tmdb, poster = e.optStr("poster").ifBlank { null }, backdrop = e.optStr("fondo").ifBlank { null },
        )
    }

    private val knownAppMovies: Set<Int>
        get() = appPacks.value.orEmpty().flatMap { p -> p.nodes.filter { !it.tv }.mapNotNull { it.tmdb } }.toHashSet()

    private suspend fun buildTmdbPacks() {
        if (!_settings.value.tmdb || !hasTmdb) return
        if (synchronized(sets) { buildingTmdb.also { buildingTmdb = true } }) return
        try { buildTmdbPacksNow() } finally { synchronized(sets) { buildingTmdb = false } }
    }

    private suspend fun buildTmdbPacksNow() {
        val saved = SagaStorage.load("tmdb")?.let { runCatching { json.parseToJsonElement(it).jsonObject }.getOrNull() }.orEmpty().toMutableMap()
        val known = knownAppMovies
        val now = SagaDates.nowMs()
        var changed = false
        val built = ArrayList<FranchisePack>()
        for ((i, name) in moreSagas.withIndex()) {
            var e = saved[name] as? JsonObject
            val stale = e == null || now - ((e["en"] as? JsonPrimitive)?.longOrNull ?: 0L) > 30L * 86_400_000
            if (stale) {
                delay(250)
                val found = searchCollection(name)
                val parts = found?.let { collectionParts(it.id) }
                if (found != null && parts == null) continue
                e = buildJsonObject {
                    put("en", now)
                    if (found != null && parts != null) {
                        put("id", found.id); put("nombre", found.name); put("poster", found.poster ?: ""); put("fondo", found.backdrop ?: "")
                        put("partes", parts)
                    }
                }
                saved[name] = e
                changed = true
            }
            val entry = e ?: continue
            val p = packFromTmdb(entry, i) ?: continue
            if (p.nodes.count { it.tmdb in known } * 2 < p.nodes.size && built.none { it.id == p.id }) {
                built += p
                tmdbPacks.value = built.toList()
            }
        }
        if (changed) SagaStorage.save("tmdb", JsonObject(saved).toString())
    }

    /** Una saga armada fuera de aquí (la colección de una ficha): queda entre las buscadas de esta sesión. */
    fun addSearched(p: FranchisePack) {
        if (searchedPacks.value.none { it.id == p.id }) searchedPacks.value = searchedPacks.value + p
    }

    // ───────────── Buscar ─────────────

    /** Las sagas que coinciden con lo buscado: por su nombre primero y luego por el de alguno de sus títulos. */
    fun matches(state: SagaState, text: String): List<SagaCover> {
        if (!_settings.value.search) return emptyList()
        val q = SagaText.normalized(text)
        if (q.length < 2) return emptyList()
        val byName = ArrayList<FranchisePack>()
        val byTitle = ArrayList<FranchisePack>()
        for (p in state.packs) {
            val names = listOf(SagaText.normalized(p.name), SagaText.normalized(p.shortName))
            when {
                names.any { it.contains(q) || (it.length >= 4 && q.contains(it)) } -> byName += p
                q.length >= 3 && p.nodes.any { SagaText.normalized(it.title).contains(q) } -> byTitle += p
            }
        }
        return (byName + byTitle).map(state::cover)
    }

    /** Con clave de TMDB: la colección de películas que se llame como lo buscado, armada como saga. */
    suspend fun searchTmdb(text: String) {
        val q = text.trim()
        if (!_settings.value.search || q.length < 3 || !hasTmdb || !synchronized(sets) { searching.add(q.lowercase()) }) return
        val found = searchCollection(q) ?: return
        if (state.value?.packs.orEmpty().any { it.id == "tmdb-${found.id}" }) return
        val parts = collectionParts(found.id) ?: run { synchronized(sets) { searching.remove(q.lowercase()) }; return }
        val e = buildJsonObject {
            put("id", found.id); put("nombre", found.name); put("poster", found.poster ?: ""); put("fondo", found.backdrop ?: ""); put("partes", parts)
        }
        val pack = packFromTmdb(e, 0) ?: return
        val known = knownAppMovies
        if (pack.nodes.count { it.tmdb in known } * 2 >= pack.nodes.size) return
        addSearched(pack)
    }

    // ───────────── la saga de una ficha ─────────────

    /** La saga de [meta] (una película, o una serie con saga propia), o null si no tiene. */
    fun sagaFor(state: SagaState, meta: MetaDetails, tmdbId: Int?): SagaForDetails? {
        if (!_settings.value.details) return null
        val ids = buildSet {
            add(meta.id.lowercase())
            tmdbId?.let { add("tmdb:$it") }
        }
        val isSeries = isSeries(meta.type)
        fun has(p: FranchisePack) = p.nodes.any { it.tv == isSeries && it.matches(ids) }
        val fromApp = state.packs.firstOrNull { it.origin == SagaOrigin.App && has(it) } ?: state.packs.firstOrNull { it.origin != SagaOrigin.App && has(it) }
        val pack: FranchisePack
        val isNew: Boolean
        if (fromApp != null) {
            pack = fromApp; isNew = false
        } else {
            pack = if (isSeries) return null else packFromCollection(meta.collectionName, meta.collectionItems) ?: return null
            isNew = true
        }
        val nodes = pack.nodesOf(pack.routes.first())
        if (nodes.size < 2) return null
        var here: Set<String> = ids
        if (nodes.none { it.matches(ids) }) {
            val name = SagaText.normalized(meta.name)
            val year = meta.releaseInfo?.take(4)?.toIntOrNull()
            val same = nodes.filter { it.tv == isSeries && SagaText.normalized(it.title) == name }
                .ifEmpty { nodes.filter { it.tv == isSeries && year != null && it.year == year } }
            if (same.size == 1) here = here + same.first().ids.map { it.lowercase() }
        }
        val years = nodes.map { it.year }
        val lo = years.min()
        val hi = years.max()
        val allMovies = nodes.all { !it.tv }
        return SagaForDetails(
            name = pack.name,
            count = if (allMovies) (if (nodes.size == 1) "1 película" else "${nodes.size} películas") else SagaText.titles(nodes.size),
            years = if (lo == hi) "$lo" else "$lo – $hi",
            backdrop = pack.backdrop ?: SagaArt.url(nodes.first(), SagaArt.Kind.Background) ?: meta.background,
            pack = pack, isNew = isNew, here = here,
        )
    }

    /** La colección de la ficha («Rambo - Colección» y sus películas) como saga. */
    private fun packFromCollection(name: String?, items: List<MetaPreview>): FranchisePack? {
        val n = collectionName(name) ?: return null
        if (items.size < 2) return null
        val parts = items.sortedBy { it.releaseInfo?.take(4)?.ifBlank { null } ?: "9999" }.map { p ->
            buildJsonObject {
                put("id", p.id); put("nombre", p.name); put("anio", p.releaseInfo ?: ""); put("poster", p.poster ?: ""); put("fondo", p.banner ?: "")
            }
        }
        val slug = SagaText.normalized(n).replace(' ', '-').take(60).ifBlank { "saga" }
        val e = buildJsonObject { put("nombre", n); put("poster", ""); put("fondo", items.firstNotNullOfOrNull { it.banner } ?: ""); put("partes", JsonArray(parts)) }
        return packFromTmdb(e, 0, packId = "col-$slug")
    }

    /** Abre la saga de una ficha: la agrega a las de esta sesión si se armó ahí mismo. */
    fun open(saga: SagaForDetails): SagaMapRequest {
        if (saga.isNew) addSearched(saga.pack)
        return SagaMapRequest(saga.pack.id, saga.here.sorted())
    }
}

private fun JsonArray?.orEmpty(): JsonArray = this ?: JsonArray(emptyList())
private fun JsonObject?.orEmpty(): JsonObject = this ?: JsonObject(emptyMap())
