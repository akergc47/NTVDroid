package com.nuvio.app.features.sagas

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import nuvio.composeapp.generated.resources.Res
import nuvio.composeapp.generated.resources.big_shoulders_display
import org.jetbrains.compose.resources.ExperimentalResourceApi
import org.jetbrains.compose.resources.Font

/*
 * El aspecto de los mapas de Doomsday (tjklint/jellyfin-doomsday, GPL-3.0) como lo hace Nuvio One, pasado al iPhone.
 */

internal object RoadColors {
    val Ink = Color(0xFF0A0A0B)
    val Ink2 = Color(0xFF111113)
    val Ink3 = Color(0xFF19191C)
    val Line = Color.White.copy(alpha = 0.1f)
    val LineStrong = Color.White.copy(alpha = 0.22f)
    val Text = Color(0xFFF5F5F4)
    val Soft = Color(0xFFB9B9B5)
    val Muted = Color(0xFFA3A3A0)
    val Doom = Color(0xFF5CE39A)

    fun on(accent: Color): Color = if (accent.luminance() > 0.3f) Ink else Color.White
}

internal fun FranchisePack.accentColor(): Color = Color(accent.toInt())

/** Big Shoulders Display (OFL 1.1), la letra angosta de los mapas. */
@Composable
internal fun displayFont(): FontFamily = FontFamily(Font(Res.font.big_shoulders_display, FontWeight.Bold))

private val tightLine = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None)

/** Títulos y etiquetas: mayúsculas angostas y gruesas. Los tamaños son en puntos. */
@Composable
internal fun DisplayText(
    text: String, size: Float, modifier: Modifier = Modifier, color: Color = RoadColors.Text, spacing: Float = 0f,
    line: Float = 1.05f, align: TextAlign = TextAlign.Start, maxLines: Int = 1,
) = BasicText(
    text.uppercase(), modifier,
    TextStyle(
        fontFamily = displayFont(), fontWeight = FontWeight.Bold, fontSize = size.sp, color = color, letterSpacing = (size * spacing).sp,
        lineHeight = (size * line).sp, lineHeightStyle = tightLine, textAlign = align,
    ),
    overflow = TextOverflow.Ellipsis, maxLines = maxLines,
)

@Composable
internal fun BodyText(
    text: String, size: Float, modifier: Modifier = Modifier, color: Color = RoadColors.Muted, bold: Boolean = false,
    align: TextAlign = TextAlign.Start, maxLines: Int = 1,
) = BasicText(
    text, modifier,
    TextStyle(fontSize = size.sp, color = color, lineHeight = (size * 1.35f).sp, textAlign = align, fontWeight = if (bold) FontWeight.SemiBold else FontWeight.Normal),
    overflow = TextOverflow.Ellipsis, maxLines = maxLines,
)

private val greyFilter = ColorFilter.colorMatrix(ColorMatrix().apply {
    setToSaturation(0f)
    timesAssign(ColorMatrix().apply { setToScale(0.72f, 0.72f, 0.72f, 1f) })
})

/** Una imagen de internet. Si no hay o no carga, se intenta [fallback] y si tampoco, se avisa con [onMissing]. */
@Composable
internal fun RoadImage(
    url: String?, modifier: Modifier, grey: Boolean = false, scale: ContentScale = ContentScale.Crop,
    alignment: Alignment = Alignment.Center, onMissing: () -> Unit = {}, fallback: String? = null,
) {
    var current by remember(url, fallback) { mutableStateOf(url ?: fallback) }
    val u = current
    if (u == null) {
        androidx.compose.runtime.LaunchedEffect(Unit) { onMissing() }
        Box(modifier)
        return
    }
    AsyncImage(
        model = u, contentDescription = null, modifier = modifier, contentScale = scale, alignment = alignment,
        colorFilter = if (grey) greyFilter else null,
        onError = { if (u != fallback && fallback != null) current = fallback else onMissing() },
    )
}

/** El arte de siempre de un título por su IMDb (el mismo de donde salen los pósteres de los complementos). */
object SagaArt {
    enum class Kind { Poster, Background, Logo }

    fun url(node: FranchiseNode, kind: Kind): String? = when (kind) {
        Kind.Poster -> node.imdb?.let { "https://images.metahub.space/poster/medium/$it/img" } ?: node.poster
        Kind.Background -> node.imdb?.let { "https://images.metahub.space/background/medium/$it/img" } ?: node.backdrop
        Kind.Logo -> node.imdb?.let { "https://images.metahub.space/logo/medium/$it/img" }
    }

    fun tmdb(path: String, size: String): String =
        if (path.startsWith("http")) path else "https://image.tmdb.org/t/p/$size/${path.removePrefix("/")}"

    /** Las sagas de la app que traen su propio logo. */
    private val ownLogos = setOf("mcu", "harry-potter", "middle-earth", "indiana-jones", "james-bond", "monsterverse", "dceu", "arrowverse", "dcau")

    /** El título cuyo logo es el de la saga (Nuvio One). */
    private val titleLogos = mapOf(
        "alien-predator" to "tt0370263", "avatar-last-airbender" to "tt0417299", "battlestar-galactica" to "tt0407362",
        "blade-runner" to "tt0083658", "breaking-bad" to "tt0903747", "conjuring" to "tt1457767", "doctor-who" to "tt0436992",
        "evil-dead" to "tt0083907", "fast-and-furious" to "tt1013752", "final-destination" to "tt0195714",
        "hunger-games" to "tt1392170", "john-wick" to "tt2911666", "jurassic-park" to "tt0107290", "mad-max" to "tt0079501",
        "matrix" to "tt0133093", "mission-impossible" to "tt0117060", "rocky" to "tt0075148", "stargate" to "tt0111282",
        "startrek" to "tt0060028", "starwars" to "tt0076759", "the-boys" to "tt1190634", "transformers" to "tt0418279",
        "unbreakable" to "tt0217869", "xmen" to "tt0120903", "dexter" to "tt0773262", "game-of-thrones" to "tt0944947",
        "the-walking-dead" to "tt1520211",
    )

    /** El logo de la saga: el suyo (un archivo de la app), el de su título principal o (las de TMDB) ninguno. */
    @OptIn(ExperimentalResourceApi::class)
    fun logo(pack: FranchisePack): String? =
        if (pack.id in ownLogos) Res.getUri("files/sagas/logos/${pack.id}.webp")
        else titleLogos[pack.id]?.let { "https://images.metahub.space/logo/medium/$it/img" }

    @OptIn(ExperimentalResourceApi::class)
    fun emblem(name: String): String = Res.getUri("files/sagas/emblems/$name.svg")
}

/** El emblema de la saga (SVG de game-icons.net, CC BY 3.0) pintado con [brush]. */
@Composable
internal fun Emblem(name: String, size: Float, brush: Brush, modifier: Modifier = Modifier) {
    var model by remember(name) { mutableStateOf(SagaArt.emblem(name)) }
    Box(
        modifier.size(size.dp).graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen).drawWithContent {
            drawContent()
            drawRect(brush, blendMode = BlendMode.SrcIn)
        },
    ) {
        AsyncImage(
            model = model, contentDescription = null, modifier = Modifier.fillMaxSize(), contentScale = ContentScale.Fit,
            onError = { val fallback = SagaArt.emblem(FranchisePackParser.DEFAULT_EMBLEM); if (model != fallback) model = fallback },
        )
    }
}

@Composable
internal fun RoadButton(text: String, modifier: Modifier = Modifier, fill: Color? = null, playIcon: Boolean = false) {
    val shape = RoundedCornerShape(4.dp)
    val ink = if (fill != null) RoadColors.on(fill) else RoadColors.Text
    Row(
        modifier.height(42.dp).background(fill ?: Color(0xCC18181A), shape).border(1.dp, fill ?: RoadColors.LineStrong, shape).padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (playIcon) Box(Modifier.size(11.dp).drawBehind {
            drawPath(Path().apply { moveTo(size.width * .15f, 0f); lineTo(size.width, size.height / 2); lineTo(size.width * .15f, size.height); close() }, ink)
        })
        DisplayText(text, 15f, color = ink, spacing = 0.08f)
    }
}

/** Una palomita. */
@Composable
internal fun Tick(size: Float, color: Color, stroke: Float) = Box(Modifier.size(size.dp).drawBehind {
    val s = this.size.width
    drawPath(
        Path().apply { moveTo(s * .12f, s * .52f); lineTo(s * .40f, s * .80f); lineTo(s * .90f, s * .20f) }, color,
        style = Stroke(stroke.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round),
    )
})

/** Los puntitos de imprenta de un cómic. */
@Composable
internal fun rememberDots(color: Color, spacing: Float, radius: Float): Brush {
    val density = LocalDensity.current
    return remember(density, color, spacing, radius) {
        val side = with(density) { spacing.dp.toPx() }.toInt().coerceAtLeast(3)
        val bmp = ImageBitmap(side, side)
        androidx.compose.ui.graphics.Canvas(bmp).drawCircle(Offset(side / 2f, side / 2f), with(density) { radius.dp.toPx() }, Paint().apply { this.color = color; isAntiAlias = true })
        ShaderBrush(ImageShader(bmp, TileMode.Repeated, TileMode.Repeated))
    }
}

