package com.nuvio.app.features.sagas

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.PathMeasure
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.nuvio.app.core.ui.NuvioShelfSection
import com.nuvio.app.core.ui.rememberPosterCardStyleUiState
import com.nuvio.app.features.details.MetaDetails
import com.nuvio.app.features.tmdb.TmdbService

/** Lo que abre el mapa de una saga: lo da la pantalla principal, con su navegación. */
val LocalSagaOpener = staticCompositionLocalOf<(SagaMapRequest) -> Unit> { {} }

/** El estado de las sagas; null mientras se leen. Arranca el catálogo la primera vez. */
@Composable
fun rememberSagaState(): SagaState? {
    LaunchedEffect(Unit) { SagaCatalog.start() }
    val state by SagaCatalog.state.collectAsStateWithLifecycle()
    return state
}

/** Medidas de la portada en su diseño; se dibuja escalada al tamaño de los pósteres. */
private const val COVER_W = 188f
private const val COVER_H = 282f

/** La portada de una saga: su emblema con la luz de su color, su nombre o logo y su camino, encendido hasta donde vas. */
@Composable
fun SagaCoverArt(pack: FranchisePack, line: String, part: Float, modifier: Modifier = Modifier) {
    BoxWithConstraints(modifier.background(RoadColors.Ink3)) {
        val scale = constraints.maxWidth / COVER_W
        CompositionLocalProvider(LocalDensity provides Density(scale, 1f)) {
            Box(Modifier.size(COVER_W.dp, COVER_H.dp)) { DrawnCover(pack, line, SagaArt.logo(pack), part) }
        }
    }
}

@Composable
private fun DrawnCover(pack: FranchisePack, line: String, logo: String?, part: Float) {
    val accent = pack.accentColor()
    Box(
        Modifier.fillMaxSize().drawWithCache {
            val glow = Brush.radialGradient(listOf(accent.copy(alpha = 0.44f), Color.Transparent), Offset(size.width / 2, size.height * .25f), size.height * .48f)
            val k = size.width / COVER_W
            val road = Path().apply {
                moveTo(0f, 262f * k)
                cubicTo(30f * k, 254f * k, 48f * k, 270f * k, 78f * k, 266f * k)
                cubicTo(108f * k, 262f * k, 112f * k, 250f * k, 134f * k, 253f * k)
                cubicTo(156f * k, 256f * k, 166f * k, 276f * k, 188f * k, 270f * k)
            }
            val lit = Path()
            if (part > 0f) PathMeasure().apply { setPath(road, false) }.let { it.getSegment(0f, it.length * part, lit, true) }
            onDrawBehind {
                drawRect(lerp(RoadColors.Ink, accent, 0.09f))
                drawRect(glow)
                drawPath(road, Color(0xFF1C2322), style = Stroke(10f * k))
                drawPath(road, Color.White.copy(alpha = .3f), style = Stroke(k, pathEffect = PathEffect.dashPathEffect(floatArrayOf(5f * k, 5f * k))))
                if (part > 0f) drawPath(lit, accent, style = Stroke(4f * k, cap = StrokeCap.Round))
            }
        },
    )
    var written by remember(logo) { mutableStateOf(logo == null) }
    Column(Modifier.fillMaxSize().padding(start = 4.dp, end = 4.dp, top = 18.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Emblem(pack.emblem, 84f, Brush.linearGradient(listOf(Color(0xFFB9CAC6), Color(0xFF4A5F5B))))
        val size = if (pack.name.length > 18) 24f else 30f
        Box(Modifier.padding(top = 6.dp).height(94.dp).fillMaxWidth(), contentAlignment = Alignment.Center) {
            if (written) DisplayText(pack.name, size, Modifier.padding(horizontal = 8.dp), line = 1f, align = TextAlign.Center, maxLines = 3)
            else if (pack.id == "dceu") Column(horizontalAlignment = Alignment.CenterHorizontally) {
                RoadImage(logo, Modifier.size(62.dp), scale = ContentScale.Fit, onMissing = { written = true })
                DisplayText("Extended Universe", 23f, Modifier.padding(top = 5.dp))
            } else RoadImage(logo, Modifier.fillMaxSize(), scale = ContentScale.Fit, onMissing = { written = true })
        }
        Spacer(Modifier.height(6.dp))
        Box(Modifier.size(38.dp, 3.dp).background(accent))
        Spacer(Modifier.height(7.dp))
        DisplayText(line, 17f, color = Color(0xFFC4C9C6), spacing = .07f, align = TextAlign.Center)
    }
}

/** Una portada del tamaño de los pósteres de las filas, con «Saga - X» debajo. */
@Composable
fun SagaCoverCard(cover: SagaCover, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val style = rememberPosterCardStyleUiState()
    val shape = RoundedCornerShape(style.cornerRadiusDp.dp)
    Column(modifier.width(style.widthDp.dp).clickable(onClick = onClick), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        SagaCoverArt(
            cover.pack, SagaText.progressLine(cover), cover.part,
            Modifier.width(style.widthDp.dp).height(style.heightDp.dp).clip(shape).border(1.dp, RoadColors.Line, shape),
        )
        if (!style.hideLabelsEnabled) {
            Text(
                "Saga - ${cover.pack.name}", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurface,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/** La fila «Sagas» del Inicio, después de Continuar viendo. */
@Composable
fun HomeSagasSection(sectionPadding: Dp, modifier: Modifier = Modifier, itemSpacing: Dp? = null) {
    val settings by SagaCatalog.settings.collectAsStateWithLifecycle()
    val state = rememberSagaState()
    if (!settings.homeRow || state == null) return
    val covers = remember(state) { state.covers() }
    if (covers.isEmpty()) return
    val open = LocalSagaOpener.current
    NuvioShelfSection(
        title = "Sagas",
        entries = covers,
        modifier = modifier,
        headerHorizontalPadding = sectionPadding,
        rowContentPadding = PaddingValues(horizontal = sectionPadding),
        itemSpacing = itemSpacing ?: 10.dp,
        key = { it.pack.id },
    ) { c -> SagaCoverCard(c, onClick = { SagaFeedback.select(); open(SagaMapRequest(c.pack.id)) }) }
}

/** Las portadas «Saga - X» en Buscar, cuando lo buscado es una saga o uno de sus títulos. */
@Composable
fun SearchSagasSection(query: String, sectionPadding: Dp, modifier: Modifier = Modifier) {
    val settings by SagaCatalog.settings.collectAsStateWithLifecycle()
    val state = rememberSagaState()
    if (!settings.search || state == null) return
    LaunchedEffect(query) { if (query.trim().length >= 3) SagaCatalog.searchTmdb(query) }
    val covers = remember(state, query) { SagaCatalog.matches(state, query) }
    if (covers.isEmpty()) return
    val open = LocalSagaOpener.current
    NuvioShelfSection(
        title = "Sagas",
        entries = covers,
        modifier = modifier,
        headerHorizontalPadding = sectionPadding,
        rowContentPadding = PaddingValues(horizontal = sectionPadding),
        key = { it.pack.id },
    ) { c -> SagaCoverCard(c, onClick = { SagaFeedback.select(); open(SagaMapRequest(c.pack.id)) }) }
}

/** La portada «Saga - X» al final de la ficha de una película o serie con saga. */
@Composable
fun SagaDetailsSection(meta: MetaDetails, horizontalPadding: Dp, modifier: Modifier = Modifier) {
    val settings by SagaCatalog.settings.collectAsStateWithLifecycle()
    val state = rememberSagaState()
    if (!settings.details || state == null) return
    var tmdbId by remember(meta.id) { mutableStateOf<Int?>(meta.id.removePrefix("tmdb:").takeIf { meta.id.startsWith("tmdb:") }?.toIntOrNull()) }
    LaunchedEffect(meta.id) {
        if (tmdbId == null && SagaCatalog.hasTmdb) {
            tmdbId = runCatching { TmdbService.ensureTmdbId(meta.id, meta.type) }.getOrNull()?.toIntOrNull()
        }
    }
    val saga = remember(state, meta.id, meta.collectionName, tmdbId) { SagaCatalog.sagaFor(state, meta, tmdbId) } ?: return
    val open = LocalSagaOpener.current
    val cover = remember(state, saga.pack.id) { state.cover(saga.pack) }
    Column(modifier.fillMaxWidth().padding(horizontal = horizontalPadding, vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("Saga - ${saga.name}", style = MaterialTheme.typography.titleLarge, color = MaterialTheme.colorScheme.onSurface, maxLines = 1, overflow = TextOverflow.Ellipsis)
        val shape = RoundedCornerShape(10.dp)
        Row(
            Modifier.fillMaxWidth().clip(shape).background(RoadColors.Ink2).border(1.dp, RoadColors.Line, shape).clickable { open(SagaCatalog.open(saga)) },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            SagaCoverArt(saga.pack, SagaText.progressLine(cover), cover.part, Modifier.width(96.dp).height(144.dp))
            Box(Modifier.weight(1f).height(144.dp)) {
                RoadImage(saga.backdrop, Modifier.fillMaxSize(), alignment = Alignment.TopCenter)
                Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(listOf(RoadColors.Ink2, RoadColors.Ink2.copy(alpha = .55f)))))
                Column(Modifier.fillMaxSize().padding(14.dp), verticalArrangement = Arrangement.Center) {
                    DisplayText("Saga", 13f, color = saga.pack.accentColor(), spacing = .2f)
                    DisplayText(saga.name, 26f, line = 1f, maxLines = 2)
                    Spacer(Modifier.height(4.dp))
                    BodyText(listOfNotNull(saga.count, saga.years).joinToString(" · "), 13f, color = RoadColors.Soft)
                    Spacer(Modifier.height(10.dp))
                    RoadButton("Ver el mapa", fill = saga.pack.accentColor())
                }
            }
        }
    }
}
