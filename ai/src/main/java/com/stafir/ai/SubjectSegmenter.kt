package com.stafir.ai

import android.graphics.Bitmap
import android.util.Log
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.Segmentation
import com.google.mlkit.vision.segmentation.selfie.SelfieSegmenterOptions
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import com.stafir.domain.Mask
import kotlinx.coroutines.tasks.await

/**
 * Trova il soggetto principale di una foto (persona, animale, oggetto) e restituisce una maschera:
 * serve per sfocare o togliere lo sfondo. Tutto sul telefono.
 *
 * Prima prova il modello "soggetti" di Google Play Services (riconosce qualunque soggetto);
 * se non è disponibile usa quello per le persone incluso nell'app.
 */
class SubjectSegmenter : AutoCloseable {
    private val subjectLazy = lazy {
        SubjectSegmentation.getClient(SubjectSegmenterOptions.Builder().enableForegroundConfidenceMask().build())
    }
    private val selfieLazy = lazy {
        Segmentation.getClient(
            SelfieSegmenterOptions.Builder().setDetectorMode(SelfieSegmenterOptions.SINGLE_IMAGE_MODE).build(),
        )
    }
    private val subject by subjectLazy
    private val selfie by selfieLazy
    private var subjectFailed = false

    /** Quale modello ha prodotto l'ultima maschera (per mostrarlo all'utente). */
    var lastModel: String = ""
        private set

    suspend fun mask(bitmap: Bitmap): Mask? {
        val image = InputImage.fromBitmap(bitmap, 0)
        if (!subjectFailed) {
            try {
                val buf = subject.process(image).await().foregroundConfidenceMask
                if (buf != null) {
                    buf.rewind()
                    val values = FloatArray(bitmap.width * bitmap.height)
                    buf.get(values, 0, minOf(values.size, buf.remaining()))
                    lastModel = "soggetti (Google Play Services)"
                    return Mask(bitmap.width, bitmap.height, values)
                }
            } catch (e: Exception) {
                if (e is kotlinx.coroutines.CancellationException) throw e
                // Modello non ancora scaricato da Play Services o non disponibile: si usa quello per le persone.
                Log.i(TAG, "Riconoscimento soggetti non disponibile: ${e.message}")
                subjectFailed = true
            }
        }
        return try {
            val m = selfie.process(image).await()
            val buf = m.buffer.also { it.rewind() }.asFloatBuffer()
            val values = FloatArray(m.width * m.height)
            buf.get(values, 0, minOf(values.size, buf.remaining()))
            lastModel = "persone (incluso nell'app)"
            Mask(m.width, m.height, values)
        } catch (e: Exception) {
            if (e is kotlinx.coroutines.CancellationException) throw e
            Log.w(TAG, "Segmentazione non riuscita", e)
            null
        }
    }

    override fun close() {
        if (subjectLazy.isInitialized()) runCatching { subject.close() }
        if (selfieLazy.isInitialized()) runCatching { selfie.close() }
    }

    private companion object { const val TAG = "SubjectSegmenter" }
}
