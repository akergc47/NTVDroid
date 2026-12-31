package com.nuvio.app.features.sagas

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.rememberCoroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import androidx.compose.ui.Alignment
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlin.math.roundToInt
import kotlin.math.sin

/*
 * El mapa de una saga en el iPhone: una ruta a la vez, de arriba abajo, con todo el camino dibujado. Las demás sagas
 * son una fila de pestañas sobre él. Al tocar una parada se abre su ficha; al regresar, el mapa sigue en la misma parada.
 */

/** Dónde va todo en el camino, en puntos, para una pantalla de [pageWidth] de ancho. */
internal class RoadGeometry(pageWidth: Float) {
    val left = 12f
    val width = pageWidth - 2 * left
    val tileW = (pageWidth * 0.24f).coerceIn(80f, 120f)
    val tileH = tileW * 1.5f
    val step = tileH + 50f
    private val amplitude = width * 0.22f
    private val top = 28f

    fun x(index: Int): Float = width / 2 + amplitude * sin(index * 0.78f)
    fun y(inChapter: Int): Float = top + tileH / 2 + inChapter * step
    fun height(count: Int, more: Boolean): Float = y(count - 1) + tileH / 2 + if (more) 56f else 36f

    fun points(offset: Int, count: Int, more: Boolean): List<Offset> = buildList {
        add(Offset(x(offset), 0f))
        repeat(count) { add(Offset(x(offset + it), y(it))) }
        if (more) add(Offset(x(offset + count), height(count, true)))
    }

    /** Dónde empieza el tramo de cada parada (el último valor es el alto del camino). */
    fun bands(count: Int, more: Boolean): List<Float> = buildList {
        add(0f)
        for (k in 1 until count) add((y(k - 1) + y(k)) / 2)
        add(height(count, more))
    }
}

private data class Segment(val from: Offset, val c1: Offset, val c2: Offset, val to: Offset)

/** Catmull-Rom por [p] como curvas cúbicas; la pieza i termina en el punto i + 1. */
private fun segments(p: List<Offset>): List<Segment> = (0 until p.size - 1).map { i ->
    val a = p[maxOf(0, i - 1)]
    val b = p[i]
    val c = p[i + 1]
    val d = p[minOf(p.size - 1, i + 2)]
    Segment(b, Offset(b.x + (c.x - a.x) / 6, b.y + (c.y - a.y) / 6), Offset(c.x - (d.x - b.x) / 6, c.y - (d.y - b.y) / 6), c)
}

/** Paradas seguidas con el mismo grupo. [offset] es el lugar de la primera en la ruta. */
internal data class RoadChapter(val title: String, val offset: Int, val stops: List<FranchiseStop>, val finale: FranchiseFinale? = null) {
    val cast: List<Pair<FranchiseCharacter, FranchiseStop>> = stops.flatMap { s -> s.node.introduces.map { it to s } }.take(9)
}

internal fun chaptersOf(stops: List<FranchiseStop>, untitled: String, finale: FranchiseFinale?): List<RoadChapter> {
    val out = ArrayList<RoadChapter>()
    var start = 0
    for (i in 1..stops.size) {
        if (i == stops.size || stops[i].node.group != stops[start].node.group || stops[i].node.key == FranchiseFinale.FINALE_KEY) {
            out += RoadChapter(stops[start].node.group.ifBlank { untitled }, start, stops.subList(start, i).toList(),
                finale.takeIf { stops[start].node.key == FranchiseFinale.FINALE_KEY })
            start = i
        }
    }
    return out
}

private sealed interface MapItem {
    val key: String
    data object Hero : MapItem { override val key = "hero" }
    data object Tabs : MapItem { override val key = "tabs" }
    data class Card(val chapter: Int) : MapItem { override val key = "card-$chapter" }
    data class Stop(val chapter: Int, val inChapter: Int, val index: Int) : MapItem { override val key = "stop-$index" }
    data object Ending : MapItem { override val key = "ending" }
}

/**
 * El mapa de una saga. [request]: la saga y, abierto desde una ficha, los ids de ese título (su parada lleva «Este título»
 * y el mapa empieza en ella). [onOpenStop]: abre la ficha del título de una parada.
 */
@Composable
fun SagaMapScreen(request: SagaMapRequest, onBack: () -> Unit, onOpenStop: (FranchiseNode) -> Unit, modifier: Modifier = Modifier) {
    val state = rememberSagaState()
    val settings by SagaCatalog.settings.collectAsStateWithLifecycle()
    var shown by rememberSaveable(request.packId) { mutableStateOf(request.packId) }
    val here = remember(request) { request.here.map { it.lowercase() }.toSet() }
    Box(modifier.fillMaxSize().background(RoadColors.Ink)) {
        val pack = state?.pack(shown)
        if (state != null && pack != null) {
            val route = state.route(pack)
            val stops = remember(state, pack, route) { state.stops(pack, route) }
            val tabs = remember(state) { state.covers().map { it.pack } }
            MapList(
                pack = pack, route = route, stops = stops, tabs = tabs, here = here, lockedStops = settings.lockedStops,
                onPack = { shown = it }, onRoute = { SagaCatalog.chooseRoute(pack.id, it) }, onOpenStop = onOpenStop,
            )
        } else if (state != null) {
            Column(Modifier.align(Alignment.Center).padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                DisplayText("Esta saga ya no está", 24f)
            }
        }
        Box(
            Modifier.windowInsetsPadding(WindowInsets.statusBars).padding(12.dp).size(40.dp).clip(CircleShape)
                .background(Color.Black.copy(alpha = .55f)).clickable(onClick = onBack),
            contentAlignment = Alignment.Center,
        ) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Atrás", tint = Color.White) }
    }
}

@Composable
private fun MapList(
    pack: FranchisePack, route: FranchiseRoute, stops: List<FranchiseStop>, tabs: List<FranchisePack>, here: Set<String>, lockedStops: Boolean,
    onPack: (String) -> Unit, onRoute: (String) -> Unit, onOpenStop: (FranchiseNode) -> Unit,
) {
    val accent = pack.accentColor()
    val next = remember(stops) { FranchiseProgress.nextUp(stops) }
    val chapters = remember(stops, pack) { chaptersOf(stops, "La saga", pack.finale) }
    val ending = pack.finale.takeIf { chapters.none { it.finale != null } }
    val mapItems = remember(chapters, ending) {
        buildList {
            add(MapItem.Hero)
            add(MapItem.Tabs)
            chapters.forEachIndexed { ci, ch ->
                add(MapItem.Card(ci))
                ch.stops.indices.forEach { add(MapItem.Stop(ci, it, ch.offset + it)) }
            }
            if (ending != null) add(MapItem.Ending)
        }
    }
    val list = rememberLazyListState()
    // abierto desde una ficha: empieza en la parada de ese título (una vez; al regresar se queda donde estaba)
    var placed by rememberSaveable(pack.id) { mutableStateOf(false) }
    LaunchedEffect(pack.id, route.id, mapItems) {
        if (placed) return@LaunchedEffect
        placed = true
        val at = stops.indexOfFirst { it.node.matches(here) }
        if (at >= 0) {
            val idx = mapItems.indexOfFirst { it is MapItem.Stop && it.index == at }
            if (idx > 0) list.scrollToItem(maxOf(0, idx - 1))
        }
    }
    // al cambiar de saga con las pestañas, el mapa nuevo se ve desde sus pestañas
    var lastPack by rememberSaveable { mutableStateOf(pack.id) }
    LaunchedEffect(pack.id) {
        if (lastPack != pack.id) {
            lastPack = pack.id
            list.scrollToItem(1)
        }
    }
    // un clic cada vez que otra parada queda arriba al deslizar (como el sonido al moverse en la Apple TV)
    LaunchedEffect(list, mapItems) {
        var last = -1
        var lastAt = 0L
        snapshotFlow { list.firstVisibleItemIndex }
            .map { i -> (mapItems.getOrNull(i) as? MapItem.Stop)?.index ?: -1 }
            .distinctUntilChanged()
            .collect { stopIndex ->
                val now = SagaDates.nowMs()
                if (stopIndex >= 0 && last >= 0 && stopIndex != last && list.isScrollInProgress && now - lastAt > 90) {
                    SagaFeedback.move()
                    lastAt = now
                }
                last = stopIndex
            }
    }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val geo = remember(maxWidth) { RoadGeometry(maxWidth.value) }
        LazyColumn(state = list, modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 48.dp)) {
            items(mapItems, key = { "${pack.id}-${route.id}-${it.key}" }) { item ->
                when (item) {
                    MapItem.Hero -> Hero(pack, route, stops, next, accent, onOpenStop)
                    MapItem.Tabs -> Column {
                        PackTabs(tabs, pack, onPack)
                        RouteTabs(pack, route, accent, onRoute)
                    }
                    is MapItem.Card -> {
                        val ch = chapters[item.chapter]
                        if (ch.finale != null) Finale(ch.finale, out = true, geo = geo)
                        else ChapterCard(item.chapter, ch, accent, geo)
                    }
                    is MapItem.Stop -> {
                        val ch = chapters[item.chapter]
                        val more = item.chapter < chapters.lastIndex || ending != null
                        RoadBand(ch, item.inChapter, more, geo, accent, next, here, lockedStops, onOpenStop)
                    }
                    MapItem.Ending -> ending?.let { Finale(it, out = false, geo = geo) }
                }
            }
        }
    }
}

// ───────────── arriba ─────────────

@Composable
private fun Hero(pack: FranchisePack, route: FranchiseRoute, stops: List<FranchiseStop>, next: FranchiseStop?, accent: Color, onOpenStop: (FranchiseNode) -> Unit) {
    val at = next ?: stops.last()
    val n = at.node
    Box(Modifier.fillMaxWidth().height(520.dp).background(RoadColors.Ink2)) {
        RoadImage(SagaArt.url(n, SagaArt.Kind.Background), Modifier.fillMaxSize(), alignment = BiasAlignment(0f, -.5f), fallback = pack.backdrop)
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to RoadColors.Ink.copy(alpha = .35f), .3f to Color.Transparent, .62f to RoadColors.Ink.copy(alpha = .75f), 1f to RoadColors.Ink)))
        Column(Modifier.fillMaxSize().padding(start = 20.dp, end = 20.dp, bottom = 18.dp), verticalArrangement = Arrangement.Bottom) {
            Row {
                DisplayText(pack.name, 13f, color = RoadColors.Muted, spacing = .16f)
                DisplayText("  /  ", 13f, color = accent)
                DisplayText(SagaText.spanish(route.name), 13f, color = RoadColors.Muted, spacing = .16f)
            }
            Spacer(Modifier.height(10.dp))
            val fill = if (next == null) RoadColors.Text else accent
            DisplayText(
                when { next == null -> "Completa"; next.status == StopStatus.IN_PROGRESS -> "Continúa"; else -> "A continuación" },
                13f, Modifier.background(fill).padding(start = 8.dp, end = 8.dp, top = 3.dp, bottom = 2.dp), RoadColors.on(fill), .16f,
            )
            Spacer(Modifier.height(10.dp))
            var noLogo by remember(n.key) { mutableStateOf(n.imdb == null) }
            if (noLogo) {
                DisplayText(n.title, if (n.title.length > 16) 40f else 56f, Modifier.fillMaxWidth(), line = .95f, maxLines = 2)
            } else RoadImage(SagaArt.url(n, SagaArt.Kind.Logo), Modifier.width(260.dp).height(90.dp), scale = ContentScale.Fit, alignment = Alignment.BottomStart, onMissing = { noLogo = true })
            Spacer(Modifier.height(10.dp))
            DisplayText(listOfNotNull(n.year.toString(), n.group.ifBlank { null }, SagaText.part(n), at.episodeLabel?.takeIf { next != null }).joinToString(" · "), 15f, color = RoadColors.Soft, spacing = .08f)
            if (at.status == StopStatus.IN_PROGRESS && at.totalEpisodes != null) {
                Spacer(Modifier.height(8.dp))
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(Modifier.width(120.dp).height(4.dp).background(Color.White.copy(alpha = .2f))) {
                        Box(Modifier.fillMaxHeight().fillMaxWidth(at.fraction.coerceIn(0f, 1f)).background(accent))
                    }
                    BodyText("${at.watchedEpisodes} de ${at.totalEpisodes} episodios", 12f, color = RoadColors.Soft)
                }
            }
            Spacer(Modifier.height(14.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                if (next != null) RoadButton(SagaText.continueLabel(next), Modifier.clickable { SagaFeedback.select(); onOpenStop(next.node) }, fill = accent, playIcon = true)
                RoadButton("Detalles", Modifier.clickable { SagaFeedback.select(); onOpenStop((next ?: stops.last()).node) })
            }
            Spacer(Modifier.height(18.dp))
            RouteProgress(stops, next, accent)
        }
    }
}

@Composable
private fun RouteProgress(stops: List<FranchiseStop>, next: FranchiseStop?, accent: Color) {
    val done = stops.count { it.isWatched }
    val cast = stops.sumOf { it.node.introduces.size }
    val met = stops.filter { it.isWatched }.sumOf { it.node.introduces.size }
    Column {
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            DisplayText("${(100f * done / stops.size.coerceAtLeast(1)).roundToInt()}%", 34f, line = .9f)
            BodyText("$done de ${stops.size} vistos", 13f, color = RoadColors.Soft)
            Spacer(Modifier.weight(1f))
            if (cast > 0) BodyText("$met de $cast personajes", 12f, color = RoadColors.Muted)
        }
        Spacer(Modifier.height(8.dp))
        Box(Modifier.fillMaxWidth().height(9.dp).drawBehind {
            val gap = 2.dp.toPx()
            val w = (size.width - gap * (stops.size - 1)) / stops.size
            val r = CornerRadius(2.dp.toPx())
            stops.forEachIndexed { i, s ->
                val x = i * (w + gap)
                val box = Size(w, size.height)
                when (s.status) {
                    StopStatus.WATCHED -> drawRoundRect(RoadColors.Text, Offset(x, 0f), box, r)
                    StopStatus.IN_PROGRESS -> {
                        drawRoundRect(Color.White.copy(alpha = .32f), Offset(x, 0f), box, r)
                        drawRoundRect(accent, Offset(x, 0f), Size(w * s.fraction.coerceIn(.2f, .9f), size.height), r)
                    }
                    else -> drawRoundRect(Color.White.copy(alpha = .16f), Offset(x, 0f), box, r)
                }
                if (s === next) {
                    val o = 2.dp.toPx()
                    drawRoundRect(accent, Offset(x - o, -o), Size(w + 2 * o, size.height + 2 * o), r, style = Stroke(1.5f.dp.toPx()))
                }
            }
        })
    }
}

@Composable
private fun PackTabs(tabs: List<FranchisePack>, pack: FranchisePack, onPack: (String) -> Unit) {
    val row = rememberLazyListState(initialFirstVisibleItemIndex = tabs.indexOfFirst { it.id == pack.id }.coerceAtLeast(0))
    LazyRow(state = row, contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        items(tabs, key = { it.id }) { p ->
            val active = p.id == pack.id
            val col = p.accentColor()
            val shape = RoundedCornerShape(50)
            Row(
                Modifier.height(34.dp).clip(shape).background(if (active) col.copy(alpha = .14f) else Color.Transparent)
                    .border(1.dp, if (active) col else RoadColors.LineStrong, shape).clickable { if (!active) { SagaFeedback.select(); onPack(p.id) } }
                    .padding(start = 10.dp, end = 13.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp),
            ) {
                Emblem(p.emblem, 18f, SolidColor(if (active) col else RoadColors.Muted))
                DisplayText(p.shortName, 15f, color = if (active) RoadColors.Text else RoadColors.Muted, spacing = .05f)
            }
        }
    }
}

@Composable
private fun RouteTabs(pack: FranchisePack, route: FranchiseRoute, accent: Color, onRoute: (String) -> Unit) {
    Column {
        LazyRow(contentPadding = PaddingValues(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            items(pack.routes, key = { it.id }) { r ->
                val active = r.id == route.id
                Row(
                    Modifier.height(44.dp).clickable { if (!active) { SagaFeedback.select(); onRoute(r.id) } }
                        .drawBehind { if (active) drawRect(accent, Offset(0f, size.height - 3.dp.toPx()), Size(size.width, 3.dp.toPx())) }
                        .padding(horizontal = 8.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    DisplayText(SagaText.spanish(r.name), 19f, color = if (active) RoadColors.Text else RoadColors.Muted, spacing = .05f)
                    BodyText("${remember(pack, r) { pack.nodesOf(r).size }}", 11f, bold = true)
                }
            }
        }
        Box(Modifier.padding(horizontal = 12.dp).fillMaxWidth().height(1.dp).background(RoadColors.Line))
        Spacer(Modifier.height(16.dp))
    }
}

// ───────────── capítulos ─────────────

@Composable
private fun ChapterCard(index: Int, ch: RoadChapter, accent: Color, geo: RoadGeometry) {
    val shape = RoundedCornerShape(6.dp)
    val scene = ch.stops.last().node
    val dots = rememberDots(Color.White.copy(alpha = .16f), 6f, 1f)
    val faces by SagaCatalog.faces.collectAsStateWithLifecycle()
    val faceIds by SagaCatalog.faceIds.collectAsStateWithLifecycle()
    val openPerson = LocalPersonOpener.current
    val scope = rememberCoroutineScope()
    if (ch.cast.isNotEmpty()) LaunchedEffect(ch.stops.first().node.key) { SagaCatalog.requestFaces(ch.cast.map { it.second.node }.distinct()) }
    Box(
        Modifier.padding(horizontal = geo.left.dp).fillMaxWidth().clip(shape)
            .background(Brush.linearGradient(listOf(RoadColors.Ink3, RoadColors.Ink))).background(dots),
    ) {
        RoadImage(SagaArt.url(scene, SagaArt.Kind.Background), Modifier.matchParentSize(), alignment = BiasAlignment(0f, -.4f))
        Box(Modifier.matchParentSize().background(Brush.verticalGradient(.2f to RoadColors.Ink.copy(alpha = .35f), 1f to RoadColors.Ink.copy(alpha = .94f))))
        Box(Modifier.matchParentSize().border(1.dp, RoadColors.Line, shape))
        Column(Modifier.fillMaxWidth().padding(start = 18.dp, end = 18.dp, top = 64.dp, bottom = 18.dp)) {
            DisplayText("Capítulo ${(index + 1).toString().padStart(2, '0')}", 13f, color = accent, spacing = .22f)
            Spacer(Modifier.height(4.dp))
            val n = ch.title.length
            DisplayText(ch.title, if (n > 30) 30f else if (n > 18) 40f else 52f, line = 1f, maxLines = 3)
            Spacer(Modifier.height(8.dp))
            val years = ch.stops.map { it.node.year }
            val lo = years.min()
            val hi = years.max()
            Row(verticalAlignment = Alignment.CenterVertically) {
                listOf(if (lo == hi) "$lo" else "$lo – $hi", SagaText.titles(ch.stops.size), "${ch.stops.count { it.isWatched }} vistos").forEachIndexed { i, f ->
                    if (i > 0) Box(Modifier.padding(horizontal = 8.dp).size(4.dp).background(accent))
                    DisplayText(f, 14f, color = RoadColors.Soft, spacing = .08f)
                }
            }
            if (ch.cast.isNotEmpty()) {
                Spacer(Modifier.height(16.dp))
                DisplayText("Presenta", 12f, color = RoadColors.Muted, spacing = .2f)
                Spacer(Modifier.height(10.dp))
                LazyRow(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    items(ch.cast, key = { "${it.first.name}-${it.second.node.key}" }) { (who, stop) ->
                        val url = who.image?.let { SagaArt.tmdb(it, "w185") } ?: faces[SagaCatalog.faceKey(who.actor)]?.ifEmpty { null }
                        Face(who, stop, url, accent) {
                            SagaFeedback.select()
                            scope.launch {
                                val id = faceIds[SagaCatalog.faceKey(who.actor)] ?: SagaCatalog.findPerson(who.actor)
                                if (id != null) openPerson(id, who.actor, url)
                            }
                        }
                    }
                }
            }
        }
    }
    Spacer(Modifier.height(4.dp))
}

@Composable
private fun Face(who: FranchiseCharacter, stop: FranchiseStop, url: String?, accent: Color, onClick: () -> Unit) {
    val met = stop.isWatched
    Column(Modifier.width(70.dp).clickable(onClick = onClick), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            Modifier.size(56.dp).drawBehind {
                val w = (if (met) 2.5f else 1.5f).dp.toPx()
                drawCircle(if (met) accent else Color.White.copy(alpha = .14f), size.width / 2 + w / 2, style = Stroke(w))
            }.clip(CircleShape).background(RoadColors.Ink3),
            contentAlignment = Alignment.Center,
        ) {
            DisplayText(who.name.split(' ').filter { it.isNotBlank() }.take(2).joinToString("") { it.take(1) }, 18f, color = Color(0xFF7B7B76))
            if (url != null) RoadImage(url, Modifier.fillMaxSize(), grey = !met, alignment = BiasAlignment(0f, -.6f))
        }
        Spacer(Modifier.height(6.dp))
        DisplayText(who.name, 13f, color = if (met) RoadColors.Text else RoadColors.Muted, line = 1f, align = TextAlign.Center, maxLines = 2)
        BodyText(stop.node.title, 10f, align = TextAlign.Center)
    }
}

// ───────────── el camino ─────────────

/** El tramo de camino de una parada: su pedazo de curva, su póster y su nombre. */
@Composable
private fun RoadBand(
    ch: RoadChapter, i: Int, more: Boolean, geo: RoadGeometry, accent: Color, next: FranchiseStop?, here: Set<String>, lockedStops: Boolean,
    onOpenStop: (FranchiseNode) -> Unit,
) {
    val count = ch.stops.size
    val bands = remember(geo, count, more) { geo.bands(count, more) }
    val segs = remember(geo, ch.offset, count, more) { segments(geo.points(ch.offset, count, more)) }
    val lastWatched = ch.stops.indexOfLast { it.isWatched }
    val lit = if (lastWatched < 0) 0 else if (lastWatched == ch.stops.lastIndex) segs.size else lastWatched + 1
    val top = bands[i]
    val h = bands[i + 1] - top
    val stop = ch.stops[i]
    val isNext = stop === next
    val locked = lockedStops && stop.status == StopStatus.NOT_STARTED && !isNext
    val x = geo.left + geo.x(ch.offset + i)
    val y = geo.y(i) - top
    val open = { SagaFeedback.select(); onOpenStop(stop.node) }
    val density = LocalDensity.current
    Box(Modifier.fillMaxWidth().height(h.dp).drawBehind {
        val u = density.density
        // solo las curvas que pasan por este tramo
        val near = segs.indices.filter { segs[it].to.y >= top - 40f && segs[it].from.y <= top + h + 40f }
        clipRect {
            translate(geo.left * u, -top * u) {
                fun stroke(color: Color, width: Float, effect: PathEffect? = null, cap: StrokeCap = StrokeCap.Round, until: Int = segs.size) {
                    val st = Stroke(width * u, cap = cap, pathEffect = effect)
                    near.forEach { k ->
                        if (k < until) {
                            val s = segs[k]
                            val path = Path().apply {
                                moveTo(s.from.x * u, s.from.y * u)
                                cubicTo(s.c1.x * u, s.c1.y * u, s.c2.x * u, s.c2.y * u, s.to.x * u, s.to.y * u)
                            }
                            drawPath(path, color, style = st)
                        }
                    }
                }
                stroke(Color.Black, 28f)
                stroke(Color(0xFF1D1D20), 21f)
                stroke(Color.White.copy(alpha = .35f), 2f, PathEffect.dashPathEffect(floatArrayOf(10f * u, 12f * u)), StrokeCap.Butt)
                if (lit > 0) stroke(accent, 5f, until = lit)
            }
        }
    }) {
        StopLabel(stop, x, y, geo, isNext, locked, accent, open)
        StopTile(stop, x, y, geo, ch.offset + i, isNext, locked, accent, stop.node.matches(here), open)
    }
}

@Composable
private fun BoxScope.StopLabel(stop: FranchiseStop, x: Float, y: Float, geo: RoadGeometry, isNext: Boolean, locked: Boolean, accent: Color, onClick: () -> Unit) {
    val pageW = geo.width + 2 * geo.left
    val left = x > pageW / 2
    val edge = geo.tileW / 2 + 16f
    val room = ((if (left) x - geo.left else geo.left + geo.width - x) - edge).coerceAtLeast(60f)
    val bright = isNext || stop.status == StopStatus.IN_PROGRESS
    Box(
        Modifier.offset((if (left) x - edge - room else x + edge).dp, (y - geo.tileH / 2).dp).width(room.dp).height(geo.tileH.dp),
        contentAlignment = if (left) Alignment.CenterEnd else Alignment.CenterStart,
    ) {
        val align = if (left) TextAlign.End else TextAlign.Start
        Column(
            Modifier.clickable(MutableInteractionSource(), indication = null, onClick = onClick),
            horizontalAlignment = if (left) Alignment.End else Alignment.Start, verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            DisplayText(stop.node.title, 19f, color = if (locked) Color(0xFF8A8A86) else RoadColors.Text, spacing = .01f, line = 1.04f, align = align, maxLines = 3)
            DisplayText(
                listOfNotNull(stop.node.year.toString(), SagaText.part(stop.node), SagaText.progress(stop)).joinToString(" · "),
                12f, color = if (bright) accent else RoadColors.Muted, spacing = .08f, line = 1.25f, align = align, maxLines = 3,
            )
        }
    }
}

@Composable
private fun BoxScope.StopTile(
    stop: FranchiseStop, x: Float, y: Float, geo: RoadGeometry, index: Int, isNext: Boolean, locked: Boolean, accent: Color, isHere: Boolean, onClick: () -> Unit,
) {
    val n = stop.node
    val shape = RoundedCornerShape(5.dp)
    val grow = if (isNext) 1.08f else 1f
    Box(
        Modifier.offset((x - geo.tileW / 2).dp, (y - geo.tileH / 2).dp).size(geo.tileW.dp, geo.tileH.dp)
            .graphicsLayer { scaleX = grow; scaleY = grow; rotationZ = if (index % 2 == 0) -2.5f else 2.5f }
            .drawBehind {
                for (k in 3 downTo 1) {
                    val o = (k * 3).dp.toPx()
                    drawRoundRect(Color.Black.copy(alpha = .2f), Offset(-o, -o + 6.dp.toPx()), Size(size.width + 2 * o, size.height + 2 * o), CornerRadius(o + 5.dp.toPx()))
                }
            }
            .clickable(onClick = onClick),
    ) {
        Box(Modifier.fillMaxSize().clip(shape).background(Color(0xFF141416))) {
            RoadImage(SagaArt.url(n, SagaArt.Kind.Poster), Modifier.fillMaxSize(), grey = locked, fallback = n.poster)
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(.6f to Color.Transparent, 1f to Color.Black.copy(alpha = .6f))))
            if (n.episodeFrom != null) n.partLabel?.let { EpisodeChip(it, n.isCrossover) }
            if (stop.status == StopStatus.IN_PROGRESS) Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().height(4.dp).background(Color.Black)) {
                Box(Modifier.fillMaxHeight().fillMaxWidth(stop.fraction.coerceIn(.04f, 1f)).background(accent))
            }
            if (isHere) Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(22.dp).background(Color.White), contentAlignment = Alignment.Center) {
                DisplayText(if (n.tv) "Este título" else "Esta película", 12f, color = RoadColors.Ink, spacing = .1f)
            }
        }
        Box(Modifier.fillMaxSize().drawBehind {
            val (color, w) = when {
                isHere -> Color.White to 3f
                stop.isWatched -> Color.White to 2.5f
                isNext || stop.status == StopStatus.IN_PROGRESS -> accent to 3f
                else -> Color.White.copy(alpha = .4f) to 1.2f
            }
            drawRoundRect(color, cornerRadius = CornerRadius(5.dp.toPx()), style = Stroke(w.dp.toPx(), pathEffect = if (locked) PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 4.dp.toPx())) else null))
        })
        if (locked) Lock()
        if (stop.isWatched) Box(
            Modifier.align(Alignment.TopEnd).offset(9.dp, (-9).dp).size(22.dp).background(Color.White, CircleShape).border(2.dp, Color.Black, CircleShape),
            contentAlignment = Alignment.Center,
        ) { Tick(12f, Color.Black, 2.4f) }
        if (isNext) Box(Modifier.align(Alignment.TopStart).offset(0.dp, (-18).dp).width(geo.tileW.dp).height(18.dp).background(accent), contentAlignment = Alignment.Center) {
            DisplayText(if (stop.status == StopStatus.IN_PROGRESS) "Continúa" else "A continuación", 12f, color = RoadColors.on(accent), spacing = .14f)
        }
    }
}

@Composable
private fun BoxScope.EpisodeChip(label: String, crossover: Boolean) {
    val ink = if (crossover) RoadColors.Ink else Color.White
    Column(
        Modifier.align(Alignment.BottomStart).fillMaxWidth().height((if (crossover) 36 else 22).dp).background(if (crossover) Color.White else RoadColors.Ink.copy(alpha = .9f)),
        verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (crossover) DisplayText("Crossover", 13f, color = ink, spacing = .06f)
        DisplayText(label, 13f, color = ink, spacing = .06f)
    }
}

@Composable
private fun BoxScope.Lock() = Box(
    Modifier.align(Alignment.Center).size(34.dp).background(RoadColors.Ink.copy(alpha = .8f), CircleShape).border(1.dp, Color.White.copy(alpha = .35f), CircleShape).drawBehind {
        val k = 0.7f.dp.toPx()
        val s = Stroke(2.6f * k, cap = StrokeCap.Round)
        val c = center
        drawRoundRect(Color.White, c + Offset(-9 * k, -2 * k), Size(18 * k, 14 * k), CornerRadius(2.5f * k), style = s)
        drawPath(Path().apply {
            moveTo(c.x - 5.5f * k, c.y - 2 * k)
            lineTo(c.x - 5.5f * k, c.y - 7 * k)
            cubicTo(c.x - 5.5f * k, c.y - 14.5f * k, c.x + 5.5f * k, c.y - 14.5f * k, c.x + 5.5f * k, c.y - 7 * k)
            lineTo(c.x + 5.5f * k, c.y - 2 * k)
        }, Color.White, style = s)
    },
)

// ───────────── donde termina el camino ─────────────

@Composable
private fun Finale(f: FranchiseFinale, out: Boolean, geo: RoadGeometry) {
    val shape = RoundedCornerShape(6.dp)
    val dark = Color(0xFF07130D)
    val dots = rememberDots(Color.White.copy(alpha = .16f), 6f, 1f)
    Box(Modifier.padding(horizontal = geo.left.dp, vertical = 8.dp).fillMaxWidth().clip(shape).background(dark)) {
        f.backdrop?.let { RoadImage(SagaArt.tmdb(it, "w1280"), Modifier.matchParentSize().graphicsLayer { alpha = .78f }, alignment = Alignment.TopCenter) }
        Box(Modifier.matchParentSize().background(dots).background(Brush.verticalGradient(0f to dark.copy(alpha = .1f), .45f to dark.copy(alpha = .35f), 1f to dark.copy(alpha = .9f))))
        Box(Modifier.matchParentSize().border(1.dp, RoadColors.Doom.copy(alpha = .3f), shape))
        Column(Modifier.fillMaxWidth().padding(start = 14.dp, end = 14.dp, top = if (f.backdrop != null) 150.dp else 40.dp, bottom = 24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            DisplayText(if (out) "Ya se estrenó" else "Aquí termina el camino… por ahora", 13f, color = RoadColors.Doom, spacing = .22f, align = TextAlign.Center)
            Spacer(Modifier.height(6.dp))
            DisplayText(f.title, if (f.title.length > 24) 36f else 50f, line = .95f, align = TextAlign.Center, maxLines = 2)
            Spacer(Modifier.height(10.dp))
            SagaDates.long(f.releaseDate)?.let { day ->
                val days = SagaDates.daysUntil(f.releaseDate) ?: 0
                val when_ = (if (f.streaming) "En streaming el " else "En cines el ") + day
                DisplayText(if (days > 0) (if (days == 1) "Falta 1 día" else "Faltan $days días") + " · " + when_ else when_, 14f, color = Color(0xFFC4C4C0), spacing = .08f, align = TextAlign.Center, maxLines = 2)
            }
            f.character?.let { who ->
                who.image?.let {
                    Spacer(Modifier.height(16.dp))
                    Box(Modifier.size(96.dp).clip(CircleShape).border(2.dp, RoadColors.Doom.copy(alpha = .6f), CircleShape)) {
                        RoadImage(SagaArt.tmdb(it, "w300"), Modifier.fillMaxSize(), alignment = BiasAlignment(0f, -.4f))
                    }
                }
                Spacer(Modifier.height(8.dp))
                DisplayText(who.name, 22f, color = RoadColors.Doom)
                BodyText(who.actor, 12f)
            }
        }
    }
}
