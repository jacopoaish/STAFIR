package com.stafir.app.ui.editor

import android.content.Intent
import android.graphics.Bitmap
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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

/**
 * Taglio dei video: si scelgono inizio e fine (trascinando la barra o con «Inizio qui / Fine qui»),
 * si può togliere l'audio, e si salva come nuovo video. Si può anche salvare un fotogramma come foto.
 */
@OptIn(ExperimentalMaterial3Api::class)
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
    var position by remember { mutableLongStateOf(0L) }
    var playing by remember { mutableStateOf(false) }
    var mute by remember { mutableStateOf(false) }
    var progress by remember { mutableIntStateOf(-1) } // -1 = non sta salvando
    var saveMenu by remember { mutableStateOf(false) }
    var askExit by remember { mutableStateOf(false) }
    var strip by remember { mutableStateOf<List<Bitmap>>(emptyList()) }
    val edited = start > 0 || (duration > 0 && end < duration) || mute

    // Durata vera (dal lettore) e miniature lungo il video
    LaunchedEffect(player) {
        while (player.duration <= 0) delay(100)
        if (duration <= 0 || end <= 0 || end == duration) {
            duration = player.duration
            if (end <= 0 || end > duration) end = duration
        }
        strip = withContext(Dispatchers.IO) { VideoSaver.filmstrip(ctx, m.contentUri(), duration, 8, 160) }
    }
    // Durante la riproduzione resta dentro il tratto scelto (e ricomincia dall'inizio)
    LaunchedEffect(player) {
        while (true) {
            position = player.currentPosition
            if (player.isPlaying && end > 0 && position >= end) {
                player.pause()
                player.seekTo(start)
            }
            playing = player.isPlaying
            delay(80)
        }
    }
    LaunchedEffect(mute) { player.volume = if (mute) 0f else 1f }

    fun save(share: Boolean) {
        progress = 0
        player.pause()
        scope.launch {
            try {
                val uri = VideoSaver.trimAndSave(ctx, m, start, end, mute) { progress = it }
                withContext(Dispatchers.IO) {
                    runCatching { app.container.mediaSync.sync() }
                    app.container.database.mediaDao().bumpUi()
                }
                Toast.makeText(ctx, "Salvato un nuovo video: l'originale non è cambiato", Toast.LENGTH_LONG).show()
                if (share) {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "video/mp4"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    ctx.startActivity(Intent.createChooser(send, "Condividi il video tagliato"))
                }
                onClose()
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Exception) {
                Toast.makeText(ctx, "Taglio non riuscito: ${e.message ?: e.javaClass.simpleName}", Toast.LENGTH_LONG).show()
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
                    // la foto prende la data del momento del video in cui è stata presa
                    val asPhoto = m.copy(displayName = m.displayName.substringBeforeLast('.') + "_fotogramma.jpg", dateTaken = m.dateTaken + at)
                    PhotoSaver.saveCopy(ctx, asPhoto, frame, png = false)
                    runCatching { app.container.mediaSync.sync() }
                    app.container.database.mediaDao().bumpUi()
                }
                Toast.makeText(ctx, "Fotogramma salvato come foto (${formatMs(at)})", Toast.LENGTH_LONG).show()
            } catch (e: Exception) {
                Toast.makeText(ctx, "Impossibile salvare il fotogramma", Toast.LENGTH_LONG).show()
            }
        }
    }

    BackHandler { if (progress >= 0) Unit else if (edited) askExit = true else onClose() }

    Column(Modifier.fillMaxSize().background(Color.Black)) {
        Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 4.dp, vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = { if (edited) askExit = true else onClose() }, enabled = progress < 0) {
                Icon(Icons.Filled.Close, "Chiudi l'editor", tint = Color.White)
            }
            Text("Taglia il video", color = Color.White, style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
            Box {
                Button(onClick = { saveMenu = true }, enabled = progress < 0 && end - start >= MIN_CLIP_MS) {
                    if (progress >= 0) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp) else Text("Salva")
                }
                DropdownMenu(expanded = saveMenu, onDismissRequest = { saveMenu = false }) {
                    DropdownMenuItem(text = { Text("Salva come nuovo video") }, onClick = { saveMenu = false; save(false) })
                    DropdownMenuItem(text = { Text("Salva e condividi…") }, onClick = { saveMenu = false; save(true) })
                }
            }
        }

        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
            AndroidView(
                modifier = Modifier.fillMaxSize(),
                factory = { c -> PlayerView(c).apply { this.player = player; useController = false } },
            )
            if (progress >= 0) {
                Column(
                    Modifier.background(Color.Black.copy(alpha = 0.75f), RoundedCornerShape(12.dp)).padding(20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text("Salvataggio del video… $progress%", color = Color.White)
                    Spacer(Modifier.height(8.dp))
                    LinearProgressIndicator(progress = { progress / 100f }, modifier = Modifier.width(200.dp))
                }
            }
        }

        Column(Modifier.fillMaxWidth().background(Color(0xFF121212)).navigationBarsPadding().padding(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = {
                    if (player.isPlaying) player.pause() else {
                        if (player.currentPosition < start || player.currentPosition >= end) player.seekTo(start)
                        player.play()
                    }
                }) {
                    Icon(
                        if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                        if (playing) "Pausa" else "Riproduci", tint = Color.White,
                    )
                }
                Text("${formatMs(position)} · tratto ${formatMs(start)} – ${formatMs(end)}", color = Color.White, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
                Text("Durata ${formatMs(end - start)}", color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.bodyMedium)
            }
            // Striscia di fotogrammi con la barra del taglio sopra
            Box(Modifier.fillMaxWidth().height(56.dp), contentAlignment = Alignment.Center) {
                Row(Modifier.fillMaxWidth().height(40.dp).padding(horizontal = 10.dp)) {
                    strip.forEach { b ->
                        Image(b.asImageBitmap(), null, Modifier.weight(1f).height(40.dp), contentScale = ContentScale.Crop)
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
                        modifier = Modifier.fillMaxWidth().semantics { contentDescription = "Tratto da tenere" },
                    )
                }
            }
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                OutlinedButton(onClick = {
                    val p = player.currentPosition
                    if (end - p >= MIN_CLIP_MS) start = p
                }) { Icon(Icons.Filled.ContentCut, null, Modifier.size(16.dp)); Spacer(Modifier.width(4.dp)); Text("Inizio qui") }
                OutlinedButton(onClick = {
                    val p = player.currentPosition
                    if (p - start >= MIN_CLIP_MS) end = p
                }) { Icon(Icons.Filled.ContentCut, null, Modifier.size(16.dp)); Spacer(Modifier.width(4.dp)); Text("Fine qui") }
                FilterChip(
                    selected = mute, onClick = { mute = !mute },
                    label = { Text("Senza audio") },
                    leadingIcon = { Icon(if (mute) Icons.AutoMirrored.Filled.VolumeOff else Icons.AutoMirrored.Filled.VolumeUp, null, Modifier.size(16.dp)) },
                    colors = FilterChipDefaults.filterChipColors(labelColor = Color.White, iconColor = Color.White, selectedLabelColor = Color.Black, selectedContainerColor = Color.White),
                )
                TextButton(onClick = { start = 0; end = duration; mute = false }, enabled = edited) { Text("Ripristina") }
                OutlinedButton(onClick = { saveFrame() }) {
                    Icon(Icons.Filled.PhotoCamera, null, Modifier.size(16.dp)); Spacer(Modifier.width(4.dp)); Text("Salva fotogramma come foto")
                }
            }
        }
    }

    if (askExit) {
        AlertDialog(
            onDismissRequest = { askExit = false },
            title = { Text("Uscire senza salvare?") },
            text = { Text("Il taglio andrà perso. Il video originale resta comunque com'era.") },
            confirmButton = { TextButton(onClick = { askExit = false; onClose() }) { Text("Esci") } },
            dismissButton = { TextButton(onClick = { askExit = false }) { Text("Continua") } },
        )
    }
}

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
