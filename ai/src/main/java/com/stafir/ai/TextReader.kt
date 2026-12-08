package com.stafir.ai

import android.graphics.Bitmap
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.tasks.await

/**
 * Legge il testo stampato nelle foto (scontrini, documenti, cartelli, screenshot).
 * Modello ML Kit per l'alfabeto latino incluso nell'app: funziona senza internet.
 */
class TextReader : AutoCloseable {
    val id = "mlkit-text-latin-v1"
    val displayName = "Lettura del testo (ML Kit)"

    private val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)

    /** Il testo trovato, riga per riga (vuoto se non c'è testo). */
    suspend fun read(bitmap: Bitmap): String =
        recognizer.process(InputImage.fromBitmap(bitmap, 0)).await()
            .textBlocks.joinToString("\n") { block -> block.lines.joinToString("\n") { it.text } }

    override fun close() = recognizer.close()
}
