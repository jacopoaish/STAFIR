package com.stafir.app.ui.editor

import com.stafir.domain.key

import com.stafir.domain.L

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import com.stafir.domain.Adjustments
import com.stafir.domain.ImageOps
import com.stafir.domain.Mask
import com.stafir.domain.NRect
import com.stafir.domain.PhotoFilter

/** Effetti "intelligenti" che usano il soggetto della foto. */
enum class AiEffect(val italian: String) {
    NONE(key("Nessuno")),
    BLUR_BACKGROUND(key("Sfondo sfocato")),
    COLOR_POP(key("Colore solo sul soggetto")),
    WHITE_BACKGROUND(key("Sfondo bianco")),
    TRANSPARENT_BACKGROUND(key("Sfondo trasparente")),
}

/** Tutte le modifiche di una foto: sono solo "istruzioni", l'originale non viene mai toccato. */
data class EditState(
    /** Rotazione a scatti di 90° (0, 90, 180, 270). */
    val rotation: Int = 0,
    val flipH: Boolean = false,
    /** Raddrizzamento fine in gradi (-45..45). */
    val straighten: Float = 0f,
    /** Ritaglio in frazioni della foto già ruotata. */
    val crop: NRect = NRect(),
    /** Proporzioni bloccate del ritaglio (larghezza/altezza in pixel), null = libero. */
    val cropAspect: Float? = null,
    val filter: PhotoFilter = PhotoFilter.ORIGINAL,
    val filterStrength: Float = 1f,
    val adjust: Adjustments = Adjustments(),
    val ai: AiEffect = AiEffect.NONE,
    val aiStrength: Float = 0.6f,
) {
    val isEdited: Boolean get() = this != EditState()
    val totalAdjustments: Adjustments get() = filter.adjustments.scaled(filterStrength) + adjust
    val transparent: Boolean get() = ai == AiEffect.TRANSPARENT_BACKGROUND
    val geometryKey: Triple<Int, Boolean, Float> get() = Triple(rotation, flipH, straighten)
}

/**
 * Applica le modifiche a una bitmap: prima la geometria (ruota, specchia, raddrizza, ritaglia),
 * poi colori e filtri, infine gli effetti sul soggetto. Lo stesso codice serve per l'anteprima
 * (immagine piccola, veloce) e per il salvataggio (immagine grande).
 */
object EditRenderer {

    /** Ruota, specchia e raddrizza (senza ritagliare). */
    fun geometry(src: Bitmap, s: EditState): Bitmap {
        var b = src
        if (s.rotation % 360 != 0 || s.flipH) {
            val m = Matrix()
            if (s.flipH) m.postScale(-1f, 1f)
            m.postRotate(s.rotation.toFloat())
            b = Bitmap.createBitmap(src, 0, 0, src.width, src.height, m, true)
        }
        if (s.straighten != 0f) {
            val out = Bitmap.createBitmap(b.width, b.height, Bitmap.Config.ARGB_8888)
            val scale = ImageOps.straightenScale(b.width, b.height, s.straighten)
            Canvas(out).apply {
                translate(b.width / 2f, b.height / 2f)
                rotate(s.straighten)
                scale(scale, scale)
                drawBitmap(b, -b.width / 2f, -b.height / 2f, Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG))
            }
            if (b !== src) b.recycle()
            b = out
        }
        return b
    }

    fun crop(b: Bitmap, r: NRect): Bitmap {
        if (r.isFull) return b
        val x = (r.left * b.width).toInt().coerceIn(0, b.width - 1)
        val y = (r.top * b.height).toInt().coerceIn(0, b.height - 1)
        val w = (r.width * b.width).toInt().coerceIn(1, b.width - x)
        val h = (r.height * b.height).toInt().coerceIn(1, b.height - y)
        return Bitmap.createBitmap(b, x, y, w, h)
    }

    /**
     * Colori, filtri ed effetti sul soggetto. [mask] è la maschera del soggetto calcolata
     * su questa stessa inquadratura (a qualunque risoluzione), necessaria solo con un effetto AI.
     */
    fun colors(b: Bitmap, s: EditState, subjectMask: Mask?): Bitmap {
        // senza un soggetto riconosciuto l'effetto non si applica (non sfocare tutta la foto)
        val mask = subjectMask?.takeIf { m -> m.values.any { it > 0.5f } }
        val adj = s.totalAdjustments
        if (adj.isIdentity && (s.ai == AiEffect.NONE || mask == null)) return b
        val w = b.width
        val h = b.height
        val px = IntArray(w * h)
        b.getPixels(px, 0, w, 0, 0, w, h)
        var out = if (adj.isIdentity) px else ImageOps.adjust(px, w, h, adj)
        if (mask != null) {
            out = when (s.ai) {
                AiEffect.NONE -> out
                AiEffect.BLUR_BACKGROUND -> ImageOps.blurBackground(out, w, h, mask, s.aiStrength)
                AiEffect.COLOR_POP -> ImageOps.colorPop(out, w, h, mask)
                AiEffect.WHITE_BACKGROUND -> ImageOps.removeBackground(out, w, h, mask, background = -0x1)
                AiEffect.TRANSPARENT_BACKGROUND -> ImageOps.removeBackground(out, w, h, mask, background = null)
            }
        }
        val result = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        result.setHasAlpha(s.transparent)
        result.setPixels(out, 0, w, 0, 0, w, h)
        return result
    }

    /** Copia ridotta (lato lungo al massimo [max]) per calcoli veloci come la maschera del soggetto. */
    fun downscale(b: Bitmap, max: Int): Bitmap {
        val long = maxOf(b.width, b.height)
        if (long <= max) return b
        val k = max.toFloat() / long
        return Bitmap.createScaledBitmap(b, (b.width * k).toInt().coerceAtLeast(1), (b.height * k).toInt().coerceAtLeast(1), true)
    }
}
