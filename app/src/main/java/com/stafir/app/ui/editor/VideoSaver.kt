package com.stafir.app.ui.editor

import com.stafir.domain.L

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.SpeedProvider
import androidx.media3.effect.Presentation
import androidx.media3.effect.ScaleAndRotateTransformation
import androidx.media3.effect.SpeedChangeEffect
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import com.stafir.core.db.MediaEntity
import com.stafir.core.media.contentUri
import com.stafir.domain.Span
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** Tutto quello che si vuole fare al video. */
data class VideoEdit(
    /** I tratti dell'originale da tenere, in ordine. */
    val segments: List<Span>,
    val removeAudio: Boolean = false,
    /** 0,5 = rallentato, 2 = il doppio più veloce. */
    val speed: Float = 1f,
    /** Rotazione in senso orario: 0, 90, 180, 270. */
    val rotation: Int = 0,
    /** Altri video da aggiungere in coda, interi. */
    val extras: List<Uri> = emptyList(),
) {
    /** Solo tagli: si può fare quasi senza ricodifica. */
    val onlyCuts: Boolean get() = speed == 1f && rotation % 360 == 0 && extras.isEmpty()
}

/** Esito del salvataggio. */
data class VideoSaveResult(val uri: Uri, val audioDropped: Boolean)

/**
 * Taglia e monta i video e salva il risultato come NUOVO video accanto all'originale (che resta com'è).
 * Il semplice taglio è quasi senza ricodifica: veloce e senza perdita di qualità.
 */
@OptIn(UnstableApi::class)
object VideoSaver {

    /**
     * Esporta il montaggio descritto da [edit] e lo salva.
     * [onProgress] riceve la percentuale (0..100).
     */
    suspend fun save(ctx: Context, original: MediaEntity, edit: VideoEdit, onProgress: (Int) -> Unit): VideoSaveResult {
        require(edit.segments.isNotEmpty()) { L("niente da salvare") }
        val dir = File(ctx.cacheDir, "video").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() } // resti di esportazioni precedenti
        val out = File(dir, "montaggio_${System.currentTimeMillis()}.mp4")
        try {
            val size = if (edit.extras.isEmpty()) null else withContext(Dispatchers.IO) { displaySize(ctx, original.contentUri()) }
            var audioDropped = false
            try {
                export(ctx, composition(original.contentUri(), edit, size), trimOptimized(edit), out, onProgress)
            } catch (e: ExportException) {
                // il cambio di velocità con l'audio (o l'unione di video con audio diversi) non riesce
                // su tutti i telefoni: si riprova senza audio
                if (edit.removeAudio || edit.onlyCuts) throw e
                out.delete()
                onProgress(0)
                export(ctx, composition(original.contentUri(), edit.copy(removeAudio = true), size), false, out, onProgress)
                audioDropped = true
            }
            val suffix = if (edit.onlyCuts) "tagliato" else "modificato"
            val uri = withContext(Dispatchers.IO) { insertVideo(ctx, original, out, edit.segments.first().startMs, suffix) }
            return VideoSaveResult(uri, audioDropped)
        } finally {
            out.delete()
        }
    }

    private fun trimOptimized(edit: VideoEdit) = edit.onlyCuts && edit.segments.size == 1 && !edit.removeAudio

    private fun composition(uri: Uri, edit: VideoEdit, size: Pair<Int, Int>?): Composition {
        val items = edit.segments.map { seg ->
            MediaItem.Builder()
                .setUri(uri)
                .setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder().setStartPositionMs(seg.startMs).setEndPositionMs(seg.endMs).build(),
                )
                .build()
        } + edit.extras.map { MediaItem.fromUri(it) }
        val edited = items.map { item ->
            val audio = mutableListOf<AudioProcessor>()
            val video = mutableListOf<Effect>()
            if (edit.speed != 1f) {
                if (edit.removeAudio) {
                    video += SpeedChangeEffect(edit.speed)
                } else {
                    // audio e video cambiano velocità insieme, restando sincronizzati
                    val pair = Effects.createExperimentalSpeedChangingEffect(ConstantSpeed(edit.speed))
                    audio += pair.first
                    video += pair.second
                }
            }
            // i video aggiunti prendono le dimensioni del primo
            if (size != null) video += Presentation.createForWidthAndHeight(size.first, size.second, Presentation.LAYOUT_SCALE_TO_FIT)
            EditedMediaItem.Builder(item)
                .setRemoveAudio(edit.removeAudio)
                .setEffects(Effects(audio, video))
                .build()
        }
        val builder = Composition.Builder(EditedMediaItemSequence.Builder(edited).build())
        if (edit.rotation % 360 != 0) {
            // Media3 gira in senso antiorario
            val rotate = ScaleAndRotateTransformation.Builder().setRotationDegrees((360 - edit.rotation % 360).toFloat()).build()
            builder.setEffects(Effects(emptyList(), listOf(rotate)))
        }
        // se un video non ha l'audio e un altro sì, serve una traccia audio (anche muta) per tutti
        if (!edit.removeAudio && !edit.onlyCuts) builder.experimentalSetForceAudioTrack(true)
        return builder.build()
    }

    /** Larghezza e altezza come si vede il video (già girato), arrotondate a numeri pari. */
    private fun displaySize(ctx: Context, uri: Uri): Pair<Int, Int>? {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(ctx, uri)
            val w = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: return null
            val h = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: return null
            val rot = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            val (dw, dh) = if (rot % 180 != 0) h to w else w to h
            (dw / 2 * 2) to (dh / 2 * 2)
        } catch (_: Exception) {
            null
        } finally {
            r.release()
        }
    }

    private class ConstantSpeed(private val speed: Float) : SpeedProvider {
        override fun getSpeed(timeUs: Long) = speed
        override fun getNextSpeedChangeTimeUs(timeUs: Long) = C.TIME_UNSET
    }

    private suspend fun export(
        ctx: Context, composition: Composition, trimOptimization: Boolean, out: File, onProgress: (Int) -> Unit,
    ) = withContext(Dispatchers.Main) {
        val handler = Handler(Looper.getMainLooper())
        suspendCancellableCoroutine { cont ->
            lateinit var transformer: Transformer
            val progress = ProgressHolder()
            val poll = object : Runnable {
                override fun run() {
                    if (transformer.getProgress(progress) == Transformer.PROGRESS_STATE_AVAILABLE) onProgress(progress.progress)
                    handler.postDelayed(this, 250)
                }
            }
            transformer = Transformer.Builder(ctx)
                // taglia senza ricodificare tutto il video quando possibile
                .experimentalSetTrimOptimizationEnabled(trimOptimization)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        handler.removeCallbacks(poll)
                        onProgress(100)
                        if (cont.isActive) cont.resume(Unit)
                    }

                    override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                        handler.removeCallbacks(poll)
                        if (cont.isActive) cont.resumeWithException(exportException)
                    }
                })
                .build()
            cont.invokeOnCancellation {
                handler.post {
                    handler.removeCallbacks(poll)
                    transformer.cancel()
                }
            }
            transformer.start(composition, out.absolutePath)
            handler.post(poll)
        }
    }

    private fun insertVideo(ctx: Context, original: MediaEntity, file: File, startMs: Long, suffix: String): Uri {
        val resolver = ctx.contentResolver
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.ROOT).format(Date())
        val base = original.displayName.substringBeforeLast('.').take(60)
        val folder = original.relativePath.takeIf { it.startsWith("DCIM/") || it.startsWith("Movies/") } ?: "Movies/Stafir/"
        val values = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, "${base}_${suffix}_$stamp.mp4")
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            put(MediaStore.Video.Media.RELATIVE_PATH, folder)
            // la data è quella del momento in cui inizia il primo tratto tenuto
            put(MediaStore.Video.Media.DATE_TAKEN, original.dateTaken + startMs)
            put(MediaStore.Video.Media.IS_PENDING, 1)
        }
        val collection = MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = runCatching { resolver.insert(collection, values) }.getOrNull() ?: run {
            values.put(MediaStore.Video.Media.RELATIVE_PATH, "Movies/Stafir/")
            resolver.insert(collection, values) ?: error("Impossibile creare il video")
        }
        try {
            resolver.openOutputStream(uri)!!.use { o -> file.inputStream().use { it.copyTo(o) } }
            resolver.update(uri, ContentValues().apply { put(MediaStore.Video.Media.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            runCatching { resolver.delete(uri, null, null) }
            throw e
        }
        return uri
    }

    /** Il fotogramma esatto all'istante [ms] (a piena risoluzione, già nel verso giusto). */
    fun frameAt(ctx: Context, uri: Uri, ms: Long): Bitmap? {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(ctx, uri)
            r.getFrameAtTime(ms * 1000, MediaMetadataRetriever.OPTION_CLOSEST)
        } catch (_: Exception) {
            null
        } finally {
            r.release()
        }
    }

    /** Miniature lungo il video per la striscia del taglio. */
    fun filmstrip(ctx: Context, uri: Uri, durationMs: Long, count: Int, size: Int): List<Bitmap> {
        val r = MediaMetadataRetriever()
        return try {
            r.setDataSource(ctx, uri)
            (0 until count).mapNotNull { i ->
                val t = durationMs * (2 * i + 1) / (2 * count)
                r.getScaledFrameAtTime(t * 1000, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, size, size)
            }
        } catch (_: Exception) {
            emptyList()
        } finally {
            r.release()
        }
    }
}
