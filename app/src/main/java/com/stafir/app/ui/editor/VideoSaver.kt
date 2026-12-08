package com.stafir.app.ui.editor

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import com.stafir.core.db.MediaEntity
import com.stafir.core.media.contentUri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * Taglia i video e salva il risultato come NUOVO video accanto all'originale (che resta com'è).
 * Il taglio è quasi senza ricodifica: veloce e senza perdita di qualità.
 */
@OptIn(UnstableApi::class)
object VideoSaver {

    /**
     * Esporta il tratto [startMs]..[endMs] (senza audio se [removeAudio]) e lo salva.
     * [onProgress] riceve la percentuale (0..100).
     */
    suspend fun trimAndSave(
        ctx: Context,
        original: MediaEntity,
        startMs: Long,
        endMs: Long,
        removeAudio: Boolean,
        onProgress: (Int) -> Unit,
    ): Uri {
        val dir = File(ctx.cacheDir, "video").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() } // resti di esportazioni precedenti
        val out = File(dir, "taglio_${System.currentTimeMillis()}.mp4")
        try {
            export(ctx, original.contentUri(), startMs, endMs, removeAudio, out, onProgress)
            return withContext(Dispatchers.IO) { insertVideo(ctx, original, out, startMs) }
        } finally {
            out.delete()
        }
    }

    private suspend fun export(
        ctx: Context, uri: Uri, startMs: Long, endMs: Long, removeAudio: Boolean, out: File, onProgress: (Int) -> Unit,
    ) = withContext(Dispatchers.Main) {
        val item = MediaItem.Builder()
            .setUri(uri)
            .setClippingConfiguration(
                MediaItem.ClippingConfiguration.Builder().setStartPositionMs(startMs).setEndPositionMs(endMs).build(),
            )
            .build()
        val edited = EditedMediaItem.Builder(item).setRemoveAudio(removeAudio).build()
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
                .experimentalSetTrimOptimizationEnabled(!removeAudio)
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
            transformer.start(edited, out.absolutePath)
            handler.post(poll)
        }
    }

    private fun insertVideo(ctx: Context, original: MediaEntity, file: File, startMs: Long): Uri {
        val resolver = ctx.contentResolver
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.ROOT).format(Date())
        val base = original.displayName.substringBeforeLast('.').take(60)
        val folder = original.relativePath.takeIf { it.startsWith("DCIM/") || it.startsWith("Movies/") } ?: "Movies/Stafir/"
        val values = ContentValues().apply {
            put(MediaStore.Video.Media.DISPLAY_NAME, "${base}_tagliato_$stamp.mp4")
            put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
            put(MediaStore.Video.Media.RELATIVE_PATH, folder)
            // la data è quella del momento in cui inizia il tratto tagliato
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
