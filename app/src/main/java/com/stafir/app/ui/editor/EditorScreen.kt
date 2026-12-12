package com.stafir.app.ui.editor

import com.stafir.domain.key

import com.stafir.domain.L

import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Redo
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.CenterFocusStrong
import androidx.compose.material.icons.filled.Vibration
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Compare
import androidx.compose.material.icons.filled.Crop
import androidx.compose.material.icons.filled.Flip
import androidx.compose.material.icons.filled.PhotoFilter
import androidx.compose.material.icons.filled.RotateLeft
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.TabRowDefaults
import androidx.compose.material3.TabRowDefaults.tabIndicatorOffset
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.stafir.ai.SubjectSegmenter
import com.stafir.app.StafirApp
import com.stafir.app.ui.GalleryViewModel
import com.stafir.core.db.MediaEntity
import com.stafir.core.media.contentUri
import com.stafir.domain.Adjustments
import com.stafir.domain.CropMath
import com.stafir.domain.ImageOps
import com.stafir.domain.Mask
import com.stafir.domain.NRect
import com.stafir.domain.PhotoFilter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.roundToInt

private enum class EditorTab(val italian: String) { CROP(key("Ritaglia")), ADJUST(key("Regola")), FILTERS(key("Filtri")), AI("AI") }

/** Le regolazioni manuali, in ordine di utilità. */
private enum class Tool(
    val italian: String,
    val get: (Adjustments) -> Float,
    val set: (Adjustments, Float) -> Adjustments,
    val min: Float = -1f,
) {
    DEBLUR(key("Correggi sfocatura"), { it.deblur }, { a, v -> a.copy(deblur = v) }, min = 0f),
    MOTION(key("Correggi mosso"), { it.motion }, { a, v -> a.copy(motion = v) }, min = 0f),
    EXPOSURE(key("Esposizione"), { it.exposure }, { a, v -> a.copy(exposure = v) }),
    BRIGHTNESS(key("Luminosità"), { it.brightness }, { a, v -> a.copy(brightness = v) }),
    CONTRAST(key("Contrasto"), { it.contrast }, { a, v -> a.copy(contrast = v) }),
    HIGHLIGHTS(key("Luci"), { it.highlights }, { a, v -> a.copy(highlights = v) }),
    SHADOWS(key("Ombre"), { it.shadows }, { a, v -> a.copy(shadows = v) }),
    SATURATION(key("Saturazione"), { it.saturation }, { a, v -> a.copy(saturation = v) }),
    VIBRANCE(key("Vividezza"), { it.vibrance }, { a, v -> a.copy(vibrance = v) }),
    WARMTH(key("Temperatura"), { it.warmth }, { a, v -> a.copy(warmth = v) }),
    TINT(key("Tinta"), { it.tint }, { a, v -> a.copy(tint = v) }),
    FADE(key("Sbiadito"), { it.fade }, { a, v -> a.copy(fade = v) }),
    VIGNETTE(key("Vignettatura"), { it.vignette }, { a, v -> a.copy(vignette = v) }),
    SHARPNESS(key("Nitidezza"), { it.sharpness }, { a, v -> a.copy(sharpness = v) }),
}

/** Proporzioni del ritaglio: null = libero, 0 = come la foto. */
private val ASPECTS: List<Pair<String, Float?>> = listOf(
    L("Libero") to null, L("Originale") to 0f, "1:1" to 1f, "4:3" to 4f / 3f, "3:4" to 3f / 4f, "16:9" to 16f / 9f, "9:16" to 9f / 16f,
)

private const val PREVIEW_SIDE = 1440
private const val MASK_SIDE = 1024

/**
 * Editor delle foto: ritaglio e rotazione, regolazioni, filtri ed effetti AI sul soggetto.
 * Le modifiche si vedono subito su un'anteprima; al salvataggio vengono applicate alla foto
 * in alta risoluzione e salvate come copia (l'originale non viene toccato).
 */
@Composable
fun EditorScreen(vm: GalleryViewModel, mediaId: Long, onClose: () -> Unit) {
    val ctx = LocalContext.current
    val app = ctx.applicationContext as StafirApp
    val scope = rememberCoroutineScope()
    val segmenter = remember { SubjectSegmenter() }
    DisposableEffect(Unit) { onDispose { segmenter.close() } }

    var media by remember { mutableStateOf<MediaEntity?>(null) }
    var source by remember { mutableStateOf<Bitmap?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(mediaId) {
        try {
            val m = withContext(Dispatchers.IO) { app.container.database.mediaDao().byId(mediaId) } ?: error("Foto non trovata")
            media = m
            source = withContext(Dispatchers.IO) { PhotoSaver.load(ctx, m.contentUri(), PREVIEW_SIDE) }
        } catch (e: Exception) {
            loadError = L("Impossibile aprire la foto per modificarla.")
        }
    }

    var state by remember { mutableStateOf(EditState()) }
    val undo = remember { mutableStateListOf<EditState>() }
    val redo = remember { mutableStateListOf<EditState>() }
    var gestureStart by remember { mutableStateOf<EditState?>(null) }
    fun commit(new: EditState) {
        if (new == state) return
        undo.add(state); redo.clear(); state = new
    }
    /** Durante un trascinamento (cursori, ritaglio) l'anteprima cambia ma lo storico si aggiorna solo alla fine. */
    fun live(new: EditState) { if (gestureStart == null) gestureStart = state; state = new }
    fun endGesture() {
        val start = gestureStart ?: return
        gestureStart = null
        if (start != state) { undo.add(start); redo.clear() }
    }

    var tab by remember { mutableStateOf(EditorTab.ADJUST) }
    var tool by remember { mutableStateOf(Tool.EXPOSURE) }
    var rendering by remember { mutableStateOf(false) }
    var rendered by remember { mutableStateOf<ImageBitmap?>(null) }
    var geoSize by remember { mutableStateOf(Size(1f, 1f)) }
    var showOriginal by remember { mutableStateOf(false) }
    var aiStatus by remember { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf(false) }
    var askExit by remember { mutableStateOf(false) }
    var saveMenu by remember { mutableStateOf(false) }
    var filterThumbs by remember { mutableStateOf<Map<PhotoFilter, ImageBitmap>>(emptyMap()) }

    // Cache: inquadratura (geometria) e maschera del soggetto, ricalcolate solo quando servono
    val geoCache = remember { arrayOfNulls<Any>(2) } // [chiave, bitmap]
    val maskCache = remember { arrayOfNulls<Any>(2) } // [chiave, maschera]
    suspend fun geometry(src: Bitmap, s: EditState): Bitmap {
        if (geoCache[0] == s.geometryKey) return geoCache[1] as Bitmap
        val g = EditRenderer.geometry(src, s)
        geoCache[0] = s.geometryKey; geoCache[1] = g
        return g
    }
    suspend fun maskFor(framed: Bitmap, key: Any): Mask? {
        if (maskCache[0] == key) return maskCache[1] as Mask?
        withContext(Dispatchers.Main) { aiStatus = L("Cerco il soggetto…") }
        val m = segmenter.mask(EditRenderer.downscale(framed, MASK_SIDE))
        maskCache[0] = key; maskCache[1] = m
        withContext(Dispatchers.Main) {
            aiStatus = if (m == null || m.values.none { it > 0.5f }) L("Non ho trovato un soggetto in questa foto")
            else L("Soggetto trovato · modello: %s", segmenter.lastModel)
        }
        return m
    }

    // Anteprima: si ricalcola a ogni modifica (le modifiche veloci annullano i calcoli vecchi)
    LaunchedEffect(source) {
        val src = source ?: return@LaunchedEffect
        snapshotFlow { state to (tab == EditorTab.CROP) }.collectLatest { (s, cropping) ->
            delay(20)
            rendering = true
            val bmp = withContext(Dispatchers.Default) {
                val geo = geometry(src, s)
                val framed = if (cropping) geo else EditRenderer.crop(geo, s.crop)
                val mask = if (s.ai != AiEffect.NONE) maskFor(framed, Triple(s.geometryKey, if (cropping) NRect() else s.crop, framed.width)) else null
                Triple(EditRenderer.colors(framed, s, mask), geo.width, geo.height)
            }
            rendered = bmp.first.asImageBitmap()
            rendering = false
            geoSize = Size(bmp.second.toFloat(), bmp.third.toFloat())
        }
    }
    // Miniature dei filtri sull'inquadratura attuale
    LaunchedEffect(source, tab) {
        val src = source ?: return@LaunchedEffect
        if (tab != EditorTab.FILTERS) return@LaunchedEffect
        val s = state
        filterThumbs = withContext(Dispatchers.Default) {
            val small = EditRenderer.downscale(EditRenderer.crop(geometry(src, s), s.crop), 180)
            PhotoFilter.entries.associateWith { f ->
                EditRenderer.colors(small, EditState(filter = f), null).asImageBitmap()
            }
        }
    }

    fun save(share: Boolean) {
        val m = media ?: return
        val s = state
        saving = true
        scope.launch {
            try {
                val uri: Uri = withContext(Dispatchers.Default) {
                    val full = PhotoSaver.load(ctx, m.contentUri(), PhotoSaver.MAX_SAVE_SIDE)
                    val framed = EditRenderer.crop(EditRenderer.geometry(full, s), s.crop)
                    val mask = if (s.ai != AiEffect.NONE) segmenter.mask(EditRenderer.downscale(framed, MASK_SIDE)) else null
                    val out = EditRenderer.colors(framed, s, mask)
                    withContext(Dispatchers.IO) { PhotoSaver.saveCopy(ctx, m, out, png = s.transparent) }
                }
                withContext(Dispatchers.IO) {
                    runCatching { app.container.mediaSync.sync() }
                    app.container.database.mediaDao().bumpUi()
                }
                Toast.makeText(ctx, L("Salvata una copia modificata: l'originale non è cambiato"), Toast.LENGTH_LONG).show()
                if (share) {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = if (s.transparent) "image/png" else "image/jpeg"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    ctx.startActivity(Intent.createChooser(send, L("Condividi la foto modificata")))
                }
                onClose()
            } catch (e: OutOfMemoryError) {
                Toast.makeText(ctx, L("Foto troppo grande da salvare"), Toast.LENGTH_LONG).show()
            } catch (e: Exception) {
                Toast.makeText(ctx, L("Salvataggio non riuscito: %s", e.message ?: e.javaClass.simpleName), Toast.LENGTH_LONG).show()
            } finally {
                saving = false
            }
        }
    }

    BackHandler { if (state.isEdited) askExit = true else onClose() }

    Column(Modifier.fillMaxSize().background(Color.Black)) {
        // --- Barra in alto ---
        Row(
            Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 4.dp, vertical = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onClick = { if (state.isEdited) askExit = true else onClose() }) {
                Icon(Icons.Filled.Close, L("Chiudi l'editor"), tint = Color.White)
            }
            IconButton(enabled = undo.isNotEmpty(), onClick = { redo.add(state); state = undo.removeAt(undo.lastIndex) }) {
                Icon(Icons.AutoMirrored.Filled.Undo, L("Annulla la modifica"), tint = if (undo.isNotEmpty()) Color.White else Color.Gray)
            }
            IconButton(enabled = redo.isNotEmpty(), onClick = { undo.add(state); state = redo.removeAt(redo.lastIndex) }) {
                Icon(Icons.AutoMirrored.Filled.Redo, L("Ripristina"), tint = if (redo.isNotEmpty()) Color.White else Color.Gray)
            }
            Box(
                Modifier.size(48.dp)
                    .semantics { contentDescription = L("Confronta con l'originale (tieni premuto)") }
                    .pointerInput(Unit) {
                        detectTapGestures(onPress = { showOriginal = true; tryAwaitRelease(); showOriginal = false })
                    },
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.Filled.Compare, null, tint = Color.White) }
            Spacer(Modifier.weight(1f))
            Box {
                Button(onClick = { saveMenu = true }, enabled = !saving && source != null) {
                    if (saving) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp) else Text(L("Salva"))
                }
                DropdownMenu(expanded = saveMenu, onDismissRequest = { saveMenu = false }) {
                    DropdownMenuItem(text = { Text(L("Salva una copia")) }, onClick = { saveMenu = false; save(share = false) })
                    DropdownMenuItem(text = { Text(L("Salva e condividi…")) }, onClick = { saveMenu = false; save(share = true) })
                }
            }
        }

        // --- Anteprima ---
        Box(Modifier.weight(1f).fillMaxWidth().padding(8.dp), contentAlignment = Alignment.Center) {
            val img = rendered
            when {
                loadError != null -> Text(loadError!!, color = Color.White, textAlign = TextAlign.Center)
                img == null -> CircularProgressIndicator()
                showOriginal && source != null -> Image(source!!.asImageBitmap(), L("Originale"), Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
                else -> {
                    Image(
                        img, L("Anteprima della foto modificata"), Modifier.fillMaxSize()
                            .then(if (state.transparent) Modifier.background(Color(0xFF3A3A3A)) else Modifier),
                        contentScale = ContentScale.Fit,
                    )
                    if (tab == EditorTab.CROP) {
                        CropOverlay(
                            imageW = geoSize.width, imageH = geoSize.height, rect = state.crop,
                            aspect = state.cropAspect,
                            onChange = { live(state.copy(crop = it)) },
                            onEnd = { endGesture() },
                        )
                    }
                }
            }
            if (rendering && rendered != null) {
                CircularProgressIndicator(Modifier.align(Alignment.TopEnd).padding(8.dp).size(20.dp), strokeWidth = 2.dp, color = Color.White)
            }
            if (showOriginal) {
                Text(
                    L("Originale"), color = Color.White, fontSize = 12.sp,
                    modifier = Modifier.align(Alignment.TopCenter).background(Color.Black.copy(alpha = 0.6f), RoundedCornerShape(8.dp))
                        .padding(horizontal = 8.dp, vertical = 2.dp),
                )
            }
        }

        // --- Strumenti ---
        Column(Modifier.fillMaxWidth().background(Color(0xFF121212)).navigationBarsPadding()) {
            Box(Modifier.fillMaxWidth().heightIn(min = 150.dp).padding(horizontal = 12.dp, vertical = 8.dp)) {
                when (tab) {
                    EditorTab.CROP -> CropTools(
                        state = state, imageAspect = geoSize.width / geoSize.height,
                        onCommit = { commit(it) }, onLive = { live(it) }, onEnd = { endGesture() },
                    )
                    EditorTab.ADJUST -> AdjustTools(
                        adjust = state.adjust, tool = tool, onTool = { tool = it },
                        onLive = { live(state.copy(adjust = it)) }, onEnd = { endGesture() },
                        onReset = { commit(state.copy(adjust = Adjustments())) },
                    )
                    EditorTab.FILTERS -> FilterTools(
                        state = state, thumbs = filterThumbs,
                        onPick = { commit(state.copy(filter = it, filterStrength = 1f)) },
                        onLive = { live(state.copy(filterStrength = it)) }, onEnd = { endGesture() },
                    )
                    EditorTab.AI -> AiTools(
                        state = state, status = aiStatus,
                        onAuto = {
                            val src = source ?: return@AiTools
                            scope.launch {
                                val s = state
                                val auto = withContext(Dispatchers.Default) {
                                    val small = EditRenderer.downscale(EditRenderer.crop(geometry(src, s), s.crop), 512)
                                    val px = IntArray(small.width * small.height)
                                    small.getPixels(px, 0, small.width, 0, 0, small.width, small.height)
                                    ImageOps.autoEnhance(px)
                                }
                                commit(state.copy(adjust = auto))
                                Toast.makeText(ctx, L("Foto migliorata: puoi ritoccare i valori in «Regola»"), Toast.LENGTH_SHORT).show()
                            }
                        },
                        onDeblur = {
                            val current = state.adjust.deblur
                            commit(state.copy(adjust = state.adjust.copy(deblur = if (current > 0f) current else 0.6f)))
                            tool = Tool.DEBLUR
                            tab = EditorTab.ADJUST
                            Toast.makeText(ctx, L("Sfocatura corretta: regola l'intensità con il cursore"), Toast.LENGTH_SHORT).show()
                        },
                        onMotion = {
                            val current = state.adjust.motion
                            commit(state.copy(adjust = state.adjust.copy(motion = if (current > 0f) current else 0.5f)))
                            tool = Tool.MOTION
                            tab = EditorTab.ADJUST
                            Toast.makeText(ctx, L("Mosso corretto: scegli la direzione in cui si è mossa la foto"), Toast.LENGTH_LONG).show()
                        },
                        onEffect = { commit(state.copy(ai = it)) },
                        onLive = { live(state.copy(aiStrength = it)) }, onEnd = { endGesture() },
                    )
                }
            }
            TabRow(
                selectedTabIndex = tab.ordinal, containerColor = Color(0xFF121212), contentColor = Color.White,
                indicator = { pos -> TabRowDefaults.SecondaryIndicator(Modifier.tabIndicatorOffset(pos[tab.ordinal]), color = MaterialTheme.colorScheme.primary) },
            ) {
                EditorTab.entries.forEach { t ->
                    Tab(
                        selected = tab == t, onClick = { tab = t },
                        text = { Text(L(t.italian)) },
                        icon = {
                            Icon(
                                when (t) {
                                    EditorTab.CROP -> Icons.Filled.Crop
                                    EditorTab.ADJUST -> Icons.Filled.Tune
                                    EditorTab.FILTERS -> Icons.Filled.PhotoFilter
                                    EditorTab.AI -> Icons.Filled.AutoAwesome
                                },
                                null,
                            )
                        },
                    )
                }
            }
        }
    }

    if (askExit) {
        AlertDialog(
            onDismissRequest = { askExit = false },
            title = { Text(L("Uscire senza salvare?")) },
            text = { Text(L("Le modifiche andranno perse. La foto originale resta comunque com'era.")) },
            confirmButton = { TextButton(onClick = { askExit = false; onClose() }) { Text(L("Esci")) } },
            dismissButton = { TextButton(onClick = { askExit = false }) { Text(L("Continua a modificare")) } },
        )
    }
}

// ---------- Pannelli degli strumenti ----------

@Composable
private fun ValueSlider(
    label: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    onChange: (Float) -> Unit,
    onEnd: () -> Unit,
    display: (Float) -> String = { "${(it * 100).roundToInt()}" },
) {
    Column {
        Row(Modifier.fillMaxWidth()) {
            Text(label, color = Color.White, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
            Text(display(value), color = Color.White.copy(alpha = 0.7f), style = MaterialTheme.typography.bodyMedium)
        }
        Slider(
            value = value, onValueChange = onChange, onValueChangeFinished = onEnd, valueRange = range,
            colors = SliderDefaults.colors(inactiveTrackColor = Color.White.copy(alpha = 0.25f)),
            modifier = Modifier.semantics { contentDescription = label },
        )
    }
}

@Composable
private fun Chip(label: String, selected: Boolean, onClick: () -> Unit) {
    FilterChip(
        selected = selected, onClick = onClick, label = { Text(label) },
        colors = FilterChipDefaults.filterChipColors(labelColor = Color.White, selectedLabelColor = Color.Black, selectedContainerColor = Color.White),
    )
}

@Composable
private fun CropTools(state: EditState, imageAspect: Float, onCommit: (EditState) -> Unit, onLive: (EditState) -> Unit, onEnd: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = {
                // ruotando di 90° il ritaglio non avrebbe più senso: si riparte dalla foto intera
                onCommit(state.copy(rotation = (state.rotation + 270) % 360, crop = NRect(), cropAspect = null))
            }) { Icon(Icons.Filled.RotateLeft, L("Ruota"), tint = Color.White) }
            IconButton(onClick = {
                val c = state.crop
                onCommit(state.copy(flipH = !state.flipH, crop = NRect(1 - c.right, c.top, 1 - c.left, c.bottom)))
            }) { Icon(Icons.Filled.Flip, L("Specchia"), tint = Color.White) }
            LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                items(ASPECTS) { (label, aspect) ->
                    val target = if (aspect == 0f) imageAspect else aspect
                    val locked = state.cropAspect
                    val selected = if (target == null) locked == null else locked != null && abs(locked - target) < 0.001f
                    Chip(label, selected) {
                        if (target == null) onCommit(state.copy(cropAspect = null))
                        else onCommit(state.copy(cropAspect = target, crop = ImageOps.fitAspect(NRect(), target, imageAspect)))
                    }
                }
            }
        }
        ValueSlider(
            L("Raddrizza"), state.straighten / 45f, -1f..1f,
            { onLive(state.copy(straighten = (it * 45f * 2).roundToInt() / 2f)) }, onEnd,
            display = { "${"%.1f".format(it * 45f)}°" },
        )
    }
}

@Composable
private fun AdjustTools(adjust: Adjustments, tool: Tool, onTool: (Tool) -> Unit, onLive: (Adjustments) -> Unit, onEnd: () -> Unit, onReset: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            items(Tool.entries) { t ->
                val changed = t.get(adjust) != 0f
                Chip(if (changed) "${L(t.italian)} •" else L(t.italian), t == tool) { onTool(t) }
            }
            item { if (!adjust.isIdentity) TextButton(onClick = onReset) { Text(L("Azzera tutto")) } }
        }
        ValueSlider(L(tool.italian), tool.get(adjust), tool.min..1f, { onLive(tool.set(adjust, (it * 100).roundToInt() / 100f)) }, onEnd)
        if (tool == Tool.MOTION) {
            // direzione in cui si è mossa la foto: 0° orizzontale, 90° verticale
            ValueSlider(
                L("Direzione del mosso"), adjust.motionAngle, 0f..180f,
                { onLive(adjust.copy(motionAngle = (it / 5f).roundToInt() * 5f)) }, onEnd,
                display = { "${directionSymbol(it)}  ${it.roundToInt()}°" },
            )
            if (adjust.motion > 0f) {
                Text(
                    L("Prova diverse direzioni: quella giusta rende i bordi netti senza aloni."),
                    color = Color.White.copy(alpha = 0.6f), style = MaterialTheme.typography.bodySmall,
                )
            }
        }
    }
}

/** Una linea che mostra la direzione (l'asse y dell'immagine va verso il basso). */
private fun directionSymbol(deg: Float): String = when (((deg + 22.5f) / 45f).toInt() % 4) {
    0 -> "—"; 1 -> "╲"; 2 -> "|"; else -> "╱"
}

@Composable
private fun FilterTools(state: EditState, thumbs: Map<PhotoFilter, ImageBitmap>, onPick: (PhotoFilter) -> Unit, onLive: (Float) -> Unit, onEnd: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(end = 8.dp)) {
            items(PhotoFilter.entries) { f ->
                Column(
                    Modifier.width(64.dp).clickable { onPick(f) }.semantics { contentDescription = L("Filtro %s", L(f.italian)) },
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    val thumb = thumbs[f]
                    val border = if (f == state.filter) Modifier.border(2.dp, Color.White, RoundedCornerShape(6.dp)) else Modifier
                    Box(Modifier.size(56.dp).then(border).padding(2.dp).background(Color.DarkGray, RoundedCornerShape(4.dp))) {
                        if (thumb != null) Image(thumb, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                    }
                    Text(L(f.italian), color = Color.White, fontSize = 10.sp, maxLines = 1, textAlign = TextAlign.Center)
                }
            }
        }
        if (state.filter != PhotoFilter.ORIGINAL) {
            ValueSlider(L("Intensità del filtro"), state.filterStrength, 0f..1f, onLive, onEnd)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun AiTools(
    state: EditState,
    status: String?,
    onAuto: () -> Unit,
    onDeblur: () -> Unit,
    onMotion: () -> Unit,
    onEffect: (AiEffect) -> Unit,
    onLive: (Float) -> Unit,
    onEnd: () -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        // tutti visibili: vanno a capo invece di scorrere di lato
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            OutlinedButton(onClick = onAuto) {
                Icon(Icons.Filled.AutoAwesome, null, Modifier.size(18.dp)); Spacer(Modifier.width(6.dp)); Text(L("Migliora automaticamente"))
            }
            OutlinedButton(onClick = onDeblur) {
                Icon(Icons.Filled.CenterFocusStrong, null, Modifier.size(18.dp)); Spacer(Modifier.width(6.dp)); Text(L("Correggi sfocatura"))
            }
            OutlinedButton(onClick = onMotion) {
                Icon(Icons.Filled.Vibration, null, Modifier.size(18.dp)); Spacer(Modifier.width(6.dp)); Text(L("Correggi mosso"))
            }
        }
        LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            items(AiEffect.entries) { e -> Chip(L(e.italian), state.ai == e) { onEffect(e) } }
        }
        if (state.ai == AiEffect.BLUR_BACKGROUND) {
            ValueSlider(L("Sfocatura"), state.aiStrength, 0.1f..1f, onLive, onEnd)
            if (status != null) Text(status, color = Color.White.copy(alpha = 0.7f), style = MaterialTheme.typography.bodySmall)
        } else if (state.ai != AiEffect.NONE && status != null) {
            Text(status, color = Color.White.copy(alpha = 0.7f), style = MaterialTheme.typography.bodySmall)
        } else {
            Text(
                L("Gli effetti trovano da soli il soggetto (persona, animale, oggetto). Tutto avviene sul telefono."),
                color = Color.White.copy(alpha = 0.6f), style = MaterialTheme.typography.bodySmall,
            )
        }
    }
}

// ---------- Riquadro di ritaglio ----------

@Composable
private fun CropOverlay(imageW: Float, imageH: Float, rect: NRect, aspect: Float?, onChange: (NRect) -> Unit, onEnd: () -> Unit) {
    val current by rememberUpdatedState(rect)
    val handle = with(LocalDensity.current) { 28.dp.toPx() }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val cw = constraints.maxWidth.toFloat()
        val ch = constraints.maxHeight.toFloat()
        val scale = minOf(cw / imageW, ch / imageH)
        val dw = imageW * scale
        val dh = imageH * scale
        val ox = (cw - dw) / 2
        val oy = (ch - dh) / 2
        // proporzioni in frazioni: (larghezza px / altezza px) / (proporzioni dell'immagine)
        val aspectFrac = aspect?.let { it / (imageW / imageH) }
        Canvas(
            Modifier.fillMaxSize().semantics { contentDescription = L("Riquadro di ritaglio") }.pointerInput(imageW, imageH, aspect, cw, ch) {
                var mode = -1 // 0..3 angolo, 4 = sposta
                detectDragGestures(
                    onDragStart = { p ->
                        val r = current
                        val corners = listOf(
                            Offset(ox + r.left * dw, oy + r.top * dh), Offset(ox + r.right * dw, oy + r.top * dh),
                            Offset(ox + r.right * dw, oy + r.bottom * dh), Offset(ox + r.left * dw, oy + r.bottom * dh),
                        )
                        val near = corners.indexOfFirst { (it - p).getDistance() < handle * 1.6f }
                        mode = if (near >= 0) near else 4
                    },
                    onDrag = { change, d ->
                        change.consume()
                        val dx = d.x / dw
                        val dy = d.y / dh
                        onChange(if (mode == 4) CropMath.move(current, dx, dy) else CropMath.resize(current, mode, dx, dy, aspectFrac))
                    },
                    onDragEnd = { onEnd() },
                    onDragCancel = { onEnd() },
                )
            },
        ) {
            val l = ox + rect.left * dw
            val t = oy + rect.top * dh
            val r = ox + rect.right * dw
            val b = oy + rect.bottom * dh
            val dim = Color.Black.copy(alpha = 0.55f)
            drawRect(dim, Offset(ox, oy), Size(dw, t - oy))
            drawRect(dim, Offset(ox, b), Size(dw, oy + dh - b))
            drawRect(dim, Offset(ox, t), Size(l - ox, b - t))
            drawRect(dim, Offset(r, t), Size(ox + dw - r, b - t))
            drawRect(Color.White, Offset(l, t), Size(r - l, b - t), style = Stroke(2.dp.toPx()))
            for (i in 1..2) { // regola dei terzi
                val x = l + (r - l) * i / 3
                val y = t + (b - t) * i / 3
                drawLine(Color.White.copy(alpha = 0.5f), Offset(x, t), Offset(x, b), 1.dp.toPx())
                drawLine(Color.White.copy(alpha = 0.5f), Offset(l, y), Offset(r, y), 1.dp.toPx())
            }
            val hs = 4.dp.toPx()
            listOf(Offset(l, t), Offset(r, t), Offset(r, b), Offset(l, b)).forEach { c ->
                drawCircle(Color.White, radius = hs * 2, center = c)
            }
        }
    }
}
