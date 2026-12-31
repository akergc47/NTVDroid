package com.nuvio.app.features.sagas

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.nuvio.app.core.ui.NuvioShelfSection
import com.nuvio.app.core.ui.rememberPosterCardStyleUiState
import kotlinx.coroutines.delay
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonObject

/** Una persona de TMDB: la que abre su pantalla con sus películas y series. */
@Immutable
data class SagaPerson(val id: Int, val name: String, val photo: String?, val knownFor: String?, val popularity: Double)

/** Abre la pantalla de una persona (id de TMDB, nombre y foto). La da la pantalla principal, con su navegación. */
val LocalPersonOpener = staticCompositionLocalOf<(Int, String, String?) -> Unit> { { _, _, _ -> } }

object SagaPeopleSearch {
    private val cache = HashMap<String, List<SagaPerson>>()

    /** Las personas que se llaman como lo buscado, de la más conocida a la menos (solo las que tienen foto). */
    suspend fun search(query: String): List<SagaPerson> {
        val q = query.trim()
        if (q.length < 3 || !SagaCatalog.hasTmdb) return emptyList()
        cache[q.lowercase()]?.let { return it }
        val o = SagaCatalog.tmdbJson("search/person", mapOf("query" to q, "language" to SagaCatalog.tmdbLanguage, "include_adult" to "false")) ?: return emptyList()
        val list = (o["results"] as? JsonArray).orEmptyArray().mapNotNull { e ->
            val p = e.jsonObject
            val id = p.optInt("id").takeIf { it > 0 } ?: return@mapNotNull null
            val photo = p.optStr("profile_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w342$it" } ?: return@mapNotNull null
            val knownFor = (p["known_for"] as? JsonArray).orEmptyArray().mapNotNull { k ->
                val ko = k.jsonObject
                ko.optStr("title").ifBlank { ko.optStr("name") }.takeIf { it.isNotBlank() }
            }.take(2).joinToString(", ").ifBlank { null }
            val popularity = (p["popularity"] as? kotlinx.serialization.json.JsonPrimitive)?.content?.toDoubleOrNull() ?: 0.0
            SagaPerson(id, p.optStr("name"), photo, knownFor, popularity)
        }.filter { it.name.isNotBlank() }.sortedByDescending { it.popularity }.take(20)
        cache[q.lowercase()] = list
        return list
    }

    private fun JsonArray?.orEmptyArray(): JsonArray = this ?: JsonArray(emptyList())
}

/** En Buscar: las portadas de actrices y actores que se llaman como lo buscado (con su foto y su nombre). */
@Composable
fun SearchPeopleSection(query: String, sectionPadding: Dp, modifier: Modifier = Modifier) {
    var people by remember { mutableStateOf<List<SagaPerson>>(emptyList()) }
    LaunchedEffect(query) {
        people = emptyList()
        if (query.trim().length < 3) return@LaunchedEffect
        delay(350)
        people = runCatching { SagaPeopleSearch.search(query) }.getOrDefault(emptyList())
    }
    if (people.isEmpty()) return
    val open = LocalPersonOpener.current
    NuvioShelfSection(
        title = "Reparto",
        entries = people,
        modifier = modifier,
        headerHorizontalPadding = sectionPadding,
        rowContentPadding = PaddingValues(horizontal = sectionPadding),
        key = { it.id },
    ) { p -> PersonCard(p) { SagaFeedback.select(); open(p.id, p.name, p.photo) } }
}

/** Una portada de persona del tamaño de los pósteres: su foto y su nombre. */
@Composable
fun PersonCard(person: SagaPerson, onClick: () -> Unit) {
    val style = rememberPosterCardStyleUiState()
    val shape = RoundedCornerShape(style.cornerRadiusDp.dp)
    Column(Modifier.width(style.widthDp.dp).clickable(onClick = onClick), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.width(style.widthDp.dp).height(style.heightDp.dp).clip(shape).background(RoadColors.Ink3), contentAlignment = Alignment.Center) {
            DisplayText(person.name.split(' ').filter { it.isNotBlank() }.take(2).joinToString("") { it.take(1) }, 34f, color = RoadColors.Muted)
            RoadImage(person.photo, Modifier.fillMaxSize(), alignment = BiasAlignment(0f, -.4f))
        }
        if (!style.hideLabelsEnabled) {
            Text(person.name, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurface, maxLines = 1, overflow = TextOverflow.Ellipsis)
            person.knownFor?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}
