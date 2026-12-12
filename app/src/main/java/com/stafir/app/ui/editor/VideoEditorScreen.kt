package com.stafir.app.ui.editor

import com.stafir.domain.L

import android.content.Intent
import android.content.Context
import android.graphics.Matrix
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.offset
import androidx.compose.material.icons.automirrored.filled.RotateRight
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.VideoLibrary
import androidx.compose.material3.InputChip
import androidx.compose.material3.InputChipDefaults
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.graphicsLayer
import com.stafir.domain.Span
import com.stafir.domain.VideoCuts
import android.graphics.Bitmap
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentCut
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PhotoCamera
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.RangeSlider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import com.stafir.app.StafirApp
import com.stafir.app.ui.GalleryViewModel
import com.stafir.core.db.MediaEntity
import com.stafir.core.media.contentUri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Durata più corta che si può tenere. */
private const val MIN_CLIP_MS = 300L

private val SPEEDS = listOf(0.5f to "0,5×", 1f to "1×", 2f to "2×", 4f to "4×")

/**
 * Montaggio dei video: si scelgono inizio e fine (trascinando la barra o con «Inizio qui / Fine qui»),
 * si tolgono pezzi in mezzo, si cambia la velocità, si ruota, si aggiungono altri video in coda,
 * si può togliere l'audio, e si salva come nuovo video. Si può anche salvare un fotogramma come foto.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
@Composable
fun VideoEditorScreen(vm: GalleryViewModel, mediaId: Long, onClose: () -> Unit) {
    val ctx = LocalContext.current
    val app = ctx.applicationContext as StafirApp
    val scope = rememberCoroutineScope()

    var media by remember { mutableStateOf<MediaEntity?>(null) }
    LaunchedEffect(mediaId) { media = withContext(Dispatchers.IO) { app.container.database.mediaDao().byId(mediaId) } }
    val m = media
    if (m == null) {
        Box(Modifier.fillMaxSize().background(Color.Black), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
        return
    }

    val player = remember(m.id) {
        ExoPlayer.Builder(ctx).build().apply {
            setMediaItem(MediaItem.fromUri(m.contentUri()))
            repeatMode = Player.REPEAT_MODE_OFF
            prepare()
        }
    }
    DisposableEffect(player) { onDispose { player.release() } }

    var duration by remember { mutableLongStateOf(m.durationMs.coerceAtLeast(0)) }
    var start by remember { mutableLongStateOf(0L) }
    var end by remember { mutableLongStateOf(m.durationMs.coerceAtLeast(0)) }
    var cuts by remember { mutableStateOf<List<Span>>(emptyList()) }
    var cutFrom by remember { mutableStateOf<Long?>(null) } // inizio del pezzo da togliere, in attesa della fine
    var speed by remember { mutableFloatStateOf(1f) }
    var rotation by remember { mutableIntStateOf(0) }
    var extras by remember { mutableStateOf<List<Pair<Uri, String>>>(emptyList()) }
    var position by remember { mutableLongStateOf(0L) }
    var playing by remember { mutableStateOf(false) }
    var videoAspect by remember { mutableFloatStateOf(0f) }
    var mute by remember { mutableStateOf(false) }
    var progress by remember { mutableIntStateOf(-1) } // -1 = non sta salvando
    var saveMenu by remember { mutableStateOf(false) }
    var askExit by remember { mutableStateOf(false) }
    var strip by remember { mutableStateOf<List<Bitmap>>(emptyList()) }
    val segments = VideoCuts.keptSegments(start, end, cuts)
    val finalMs = VideoCuts.outputDuration(segments, speed)
    val edited = start > 0 || (duration > 0 && end < duration) || mute || cuts.isNotEmpty() ||
        speed != 1f || rotation != 0 || extras.isNotEmpty()

    val pickVideos = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia()) { uris ->
        if (uris.isNotEmpty()) scope.launch {
            val named = withContext(Dispatchers.IO) { uris.map { it to displayName(ctx, it) } }
            extras = extras + named
            Toast.makeText(ctx, L("Verrà unito in coda quando salvi"), Toast.LENGTH_SHORT).show()
        }
    }

    // Durata vera (dal lettore) e miniature lungo il video
    LaunchedEffect(player) {
        while (player.duration <= 0) delay(100)
        if (duration <= 0 || end <= 0 || end == duration) {
            duration = player.duration
            if (end <= 0 || end > duration) end = duration
        }
        strip = withContext(Dispatchers.IO) { VideoSaver.filmstrip(ctx, m.contentUri(), duration, 8, 160) }
    }
    // Durante la riproduzione salta i pezzi tolti e resta dentro il tratto scelto
    LaunchedEffect(player) {
        while (true) {
            position = player.currentPosition
            if (player.isPlaying) {
                val kept = VideoCuts.keptSegments(start, end, cuts)
                when (val jump = VideoCuts.previewJump(position, kept)) {
                    null -> Unit
                    -1L -> { player.pause(); kept.firstOrNull()?.let { player.seekTo(it.startMs) } }
                    else -> player.seekTo(jump)
                }
            }
            playing = player.isPlaying
            val vs = player.videoSize
            if (vs.height > 0) videoAspect = vs.width * vs.pixelWidthHeightRatio / vs.height
            delay(60)
        }
    }
    LaunchedEffect(mute) { player.volume = if (mute) 0f else 1f }
    LaunchedEffect(speed) { player.setPlaybackSpeed(speed) }

    fun save(share: Boolean) {
        progress = 0
        player.pause()
        scope.launch {
            try {
                val edit = VideoEdit(segments, mute, speed, rotation, extras.map { it.first })
                val result = VideoSaver.save(ctx, m, edit) { progress = it }
                withContext(Dispatchers.IO) {
                    runCatching { app.container.mediaSync.sync() }
                    app.container.database.mediaDao().bumpUi()
                }
                val msg = if (result.audioDropped) L("Salvato un nuovo video, ma senza audio (il telefono non riusciva a convertirlo)")
                else L("Salvato un nuovo video: l'originale non è cambiato")
                Toast.makeText(ctx, msg, Toast.LENGTH_LONG).show()
                if (share) {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "video/mp4"
                        putExtra(Intent.EXTRA_STREAM, result.uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    ctx.startActivity(Intent.createChooser(send, L("Condividi il video")))
                }
                onClose()
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Exception) {
                Toast.makeText(ctx, L("Salvataggio non riuscito: %s", e.message ?: e.javaClass.simpleName), Toast.LENGTH_LONG).show()
            } finally {
                progress = -1
            }
        }
    }

    fun saveFrame() {
        val at = player.currentPosition
        player.pause()
        scope.launch {
            try {
                withContext(Dispatchers.IO) {
                    val frame = VideoSaver.frameAt(ctx, m.contentUri(), at) ?: error("fotogramma non leggibile")
                    val turned = if (rotation == 0) frame else Bitmap.createBitmap(
                        frame, 0, 0, frame.width, frame.height, Matrix().apply { postRotate(rotation.toFloat()) }, true,
                    )
                    // la foto prende la data del momento del video in cui è stata presa
                    val asPhoto = m.copy(displayName = m.displayName.substringBeforeLast('.') + "_fotogramma.jpg", dateTaken = m.dateTaken + at)
                    PhotoSaver.saveCopy(ctx, asPhoto, turned, png = false)
                    runCatching { app.container.mediaSync.sync() }
                    app.container.database.mediaDao().bumpUi()
                }
                Toast.makeText(ctx, L("Fotogramma salvato come foto (%s)", formatMs(at)), Toast.LENGTH_LONG).show()
            } catch (e: Exception) {
                Toast.makeText(ctx, L("Impossibile salvare il fotogramma"), Toast.LENGTH_LONG).show()
            }
        }
    }

    fun reset() {
        start = 0; end = duration; mute = false; cuts = emptyList(); cutFrom = null
        speed = 1f; rotation = 0; extras = emptyList()
    }

    BackHandler { if (progress >= 0) Unit else if (edited) askExit = true else onClose() }

    Column(Modifier.fillMaxSize().background(Color.Black)) {
        Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 4.dp, vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = { if (edited) askExit = true else onClose() }, enabled = progress < 0) {
                Icon(Icons.Filled.Close, L("Chiudi l'editor"), tint = Color.White)
            }
            Text(L("Modifica il video"), color = Color.White, style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
            IconButton(onClick = { saveFrame() }, enabled = progress < 0) {
                Icon(Icons.Filled.PhotoCamera, L("Tieni questo fotogramma come foto"), tint = Color.White)
            }
            Box {
                Button(onClick = { saveMenu = true }, enabled = progress < 0 && segments.sumOf { it.length } >= MIN_CLIP_MS) {
                    if (progress >= 0) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp) else Text(L("Salva"))
                }
                DropdownMenu(expanded = saveMenu, onDismissRequest = { saveMenu = false }) {
                    DropdownMenuItem(text = { Text(L("Salva come nuovo video")) }, onClick = { saveMenu = false; save(false) })
                    DropdownMenuItem(text = { Text(L("Salva e condividi…")) }, onClick = { saveMenu = false; save(true) })
                }
            }
        }

        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().clipToBounds(), contentAlignment = Alignment.Center) {
            // anteprima della rotazione: il riquadro del video girato deve stare tutto nello schermo
            val boxW = constraints.maxWidth.toFloat()
            val boxH = constraints.maxHeight.toFloat()
            val turnedSideways = rotation % 180 != 0
            val scale = if (!turnedSideways || videoAspect <= 0f || boxH <= 0f) 1f else {
                val (cw, ch) = if (videoAspect > boxW / boxH) boxW to boxW / videoAspect else boxH * videoAspect to boxH
                minOf(boxW / ch, boxH / cw)
            }
            AndroidView(
                modifier = Modifier.fillMaxSize().graphicsLayer {
                    rotationZ = rotation.toFloat(); scaleX = scale; scaleY = scale
                },
                factory = { c -> PlayerView(c).apply { this.player = player; useController = false } },
            )
            if (progress >= 0) {
                Column(
                    Modifier.background(Color.Black.copy(alpha = 0.75f), RoundedCornerShape(12.dp)).padding(20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(L("Salvataggio del video… %s%", progress), color = Color.White)
                    Spacer(Modifier.height(8.dp))
                    LinearProgressIndicator(progress = { progress / 100f }, modifier = Modifier.width(200.dp))
                }
            }
        }

        Column(
            Modifier.fillMaxWidth().background(Color(0xFF121212)).navigationBarsPadding().padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = {
                    if (player.isPlaying) player.pause() else {
                        if (VideoCuts.previewJump(player.currentPosition, segments) != null) segments.firstOrNull()?.let { player.seekTo(it.startMs) }
                        player.play()
                    }
                }) {
                    Icon(
                        if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                        if (playing) L("Pausa") else L("Riproduci"), tint = Color.White,
                    )
                }
                Text(L("%s · tratto %s – %s", formatMs(position), formatMs(start), formatMs(end)), color = Color.White, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
                val more = if (extras.isEmpty()) "" else L(" + %s video", extras.size)
                Text(L("Durata %s%s", formatMs(finalMs), more), color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.bodyMedium)
            }
            // Striscia di fotogrammi con i pezzi tolti in rosso e la barra del taglio sopra
            Box(Modifier.fillMaxWidth().height(56.dp), contentAlignment = Alignment.Center) {
                BoxWithConstraints(Modifier.fillMaxWidth().height(40.dp).padding(horizontal = 10.dp)) {
                    Row(Modifier.fillMaxSize()) {
                        strip.forEach { b ->
                            Image(b.asImageBitmap(), null, Modifier.weight(1f).height(40.dp), contentScale = ContentScale.Crop)
                        }
                    }
                    if (duration > 0) {
                        val pending = cutFrom?.let { from -> Span(minOf(from, position), maxOf(from, position)) }
                        (VideoCuts.normalize(0, duration, cuts) + listOfNotNull(pending)).forEach { c ->
                            Box(
                                Modifier.offset(x = maxWidth * (c.startMs.toFloat() / duration))
                                    .width(maxWidth * (c.length.toFloat() / duration))
                                    .height(40.dp)
                                    .background(Color(0xAAE53935)),
                            )
                        }
                    }
                }
                if (duration > 0) {
                    RangeSlider(
                        value = start.toFloat()..end.toFloat(),
                        onValueChange = { r ->
                            val newStart = r.start.toLong()
                            val newEnd = r.endInclusive.toLong()
                            if (newEnd - newStart < MIN_CLIP_MS) return@RangeSlider
                            if (newStart != start) player.seekTo(newStart) else if (newEnd != end) player.seekTo(newEnd)
                            start = newStart; end = newEnd
                        },
                        valueRange = 0f..duration.toFloat(),
                        colors = SliderDefaults.colors(activeTrackColor = Color.White.copy(alpha = 0.35f), inactiveTrackColor = Color.Black.copy(alpha = 0.6f)),
                        modifier = Modifier.fillMaxWidth().semantics { contentDescription = L("Tratto da tenere") },
                    )
                }
            }
            // tutti i comandi visibili: vanno a capo invece di scorrere di lato
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                OutlinedButton(contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp), onClick = {
                    val p = player.currentPosition
                    if (end - p >= MIN_CLIP_MS) start = p
                }) { Icon(Icons.Filled.ContentCut, null, Modifier.size(16.dp)); Spacer(Modifier.width(4.dp)); Text(L("Inizio qui")) }
                OutlinedButton(contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp), onClick = {
                    val p = player.currentPosition
                    if (p - start >= MIN_CLIP_MS) end = p
                }) { Icon(Icons.Filled.ContentCut, null, Modifier.size(16.dp)); Spacer(Modifier.width(4.dp)); Text(L("Fine qui")) }
                val from = cutFrom
                OutlinedButton(contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp), onClick = {
                    val p = player.currentPosition
                    if (from == null) {
                        cutFrom = p
                        Toast.makeText(ctx, L("Vai alla fine del pezzo da togliere e premi «…fino a qui»"), Toast.LENGTH_SHORT).show()
                    } else {
                        val cut = Span(minOf(from, p), maxOf(from, p))
                        if (cut.length >= VideoCuts.MIN_PIECE_MS) cuts = VideoCuts.normalize(0, duration, cuts + cut)
                        cutFrom = null
                    }
                }) {
                    Icon(Icons.Filled.ContentCut, null, Modifier.size(16.dp)); Spacer(Modifier.width(4.dp))
                    Text(if (from == null) L("Togli da qui") else L("…fino a qui"))
                }
                OutlinedButton(contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp), onClick = { rotation = (rotation + 90) % 360 }) {
                    Icon(Icons.AutoMirrored.Filled.RotateRight, null, Modifier.size(16.dp)); Spacer(Modifier.width(4.dp)); Text(L("Ruota"))
                }
                FilterChip(
                    selected = mute, onClick = { mute = !mute },
                    label = { Text(L("Senza audio")) },
                    leadingIcon = { Icon(if (mute) Icons.AutoMirrored.Filled.VolumeOff else Icons.AutoMirrored.Filled.VolumeUp, null, Modifier.size(16.dp)) },
                    colors = chipColors(),
                )
                OutlinedButton(contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp), onClick = {
                    player.pause()
                    pickVideos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.VideoOnly))
                }) { Icon(Icons.Filled.VideoLibrary, null, Modifier.size(16.dp)); Spacer(Modifier.width(4.dp)); Text(L("Unisci un altro video")) }
                TextButton(onClick = { reset() }, enabled = edited) { Text(L("Ripristina")) }
            }
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Speed, null, Modifier.size(18.dp), tint = Color.White)
                Text(L("Velocità"), color = Color.White, style = MaterialTheme.typography.bodyMedium)
                SPEEDS.forEach { (value, label) ->
                    FilterChip(selected = speed == value, onClick = { speed = value }, label = { Text(label) }, colors = chipColors())
                }
                if (rotation != 0) Text(L("  ruotato di %s°", rotation), color = Color.White.copy(alpha = 0.7f), style = MaterialTheme.typography.bodySmall)
            }
            if (cuts.isNotEmpty() || extras.isNotEmpty()) {
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    cuts.forEach { c ->
                        InputChip(
                            selected = false, onClick = { cuts = cuts - c },
                            label = { Text(L("Tolto %s–%s", formatMs(c.startMs), formatMs(c.endMs))) },
                            trailingIcon = { Icon(Icons.Filled.Close, L("Rimetti il pezzo"), Modifier.size(16.dp)) },
                            colors = InputChipDefaults.inputChipColors(labelColor = Color.White, trailingIconColor = Color.White),
                        )
                    }
                    extras.forEach { e ->
                        InputChip(
                            selected = false, onClick = { extras = extras - e },
                            label = { Text("+ ${e.second}", maxLines = 1) },
                            trailingIcon = { Icon(Icons.Filled.Close, L("Non unire questo video"), Modifier.size(16.dp)) },
                            colors = InputChipDefaults.inputChipColors(labelColor = Color.White, trailingIconColor = Color.White),
                        )
                    }
                }
            }
        }
    }

    if (askExit) {
        AlertDialog(
            onDismissRequest = { askExit = false },
            title = { Text(L("Uscire senza salvare?")) },
            text = { Text(L("Le modifiche andranno perse. Il video originale resta comunque com'era.")) },
            confirmButton = { TextButton(onClick = { askExit = false; onClose() }) { Text(L("Esci")) } },
            dismissButton = { TextButton(onClick = { askExit = false }) { Text(L("Continua")) } },
        )
    }
}

@Composable
private fun chipColors() = FilterChipDefaults.filterChipColors(
    labelColor = Color.White, iconColor = Color.White, selectedLabelColor = Color.Black, selectedContainerColor = Color.White,
)

/** Il nome del file scelto, per mostrarlo nell'elenco dei video da unire. */
private fun displayName(ctx: Context, uri: Uri): String = runCatching {
    ctx.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
        if (c.moveToFirst()) c.getString(0) else null
    }
}.getOrNull() ?: "video"

/** 75_300 ms -> "1:15,3" */
internal fun formatMs(ms: Long): String {
    val t = ms.coerceAtLeast(0)
    val totalSec = t / 1000
    val tenth = (t % 1000) / 100
    val h = totalSec / 3600
    val min = (totalSec % 3600) / 60
    val sec = totalSec % 60
    return if (h > 0) "%d:%02d:%02d,%d".format(h, min, sec, tenth) else "%d:%02d,%d".format(min, sec, tenth)
}

/** Apre l'editor giusto: quello delle foto o quello dei video. */
@Composable
fun MediaEditorRoute(vm: GalleryViewModel, mediaId: Long, onClose: () -> Unit) {
    val app = LocalContext.current.applicationContext as StafirApp
    var isVideo by remember { mutableStateOf<Boolean?>(null) }
    LaunchedEffect(mediaId) {
        isVideo = withContext(Dispatchers.IO) { app.container.database.mediaDao().byId(mediaId)?.isVideo } ?: false
    }
    when (isVideo) {
        null -> Box(Modifier.fillMaxSize().background(Color.Black), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
        true -> VideoEditorScreen(vm, mediaId, onClose)
        false -> EditorScreen(vm, mediaId, onClose)
    }
}
