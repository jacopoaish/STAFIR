package com.stafir.domain

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tan

/**
 * Regolazioni di una foto. Ogni valore va da -1 a 1 (0 = nessuna modifica),
 * tranne [mono] e [sepia] che vanno da 0 a 1.
 */
data class Adjustments(
    val exposure: Float = 0f,
    val brightness: Float = 0f,
    val contrast: Float = 0f,
    val highlights: Float = 0f,
    val shadows: Float = 0f,
    val saturation: Float = 0f,
    val vibrance: Float = 0f,
    val warmth: Float = 0f,
    val tint: Float = 0f,
    val fade: Float = 0f,
    val vignette: Float = 0f,
    val sharpness: Float = 0f,
    val mono: Float = 0f,
    val sepia: Float = 0f,
    /** Correzione della sfocatura (0..1): ricostruisce i dettagli di foto sfocate o leggermente mosse. */
    val deblur: Float = 0f,
    /** Correzione del mosso (0..1): sfocatura lungo una direzione (mano che trema, soggetto in movimento). */
    val motion: Float = 0f,
    /** Direzione del mosso in gradi (0 = orizzontale, 90 = verticale), usata solo se [motion] > 0. */
    val motionAngle: Float = 0f,
) {
    val isIdentity: Boolean get() = this == Adjustments()

    /** Somma due regolazioni (es. filtro + ritocchi dell'utente), restando nei limiti. */
    operator fun plus(o: Adjustments) = Adjustments(
        exposure = c(exposure + o.exposure), brightness = c(brightness + o.brightness), contrast = c(contrast + o.contrast),
        highlights = c(highlights + o.highlights), shadows = c(shadows + o.shadows), saturation = c(saturation + o.saturation),
        vibrance = c(vibrance + o.vibrance), warmth = c(warmth + o.warmth), tint = c(tint + o.tint), fade = c(fade + o.fade),
        vignette = c(vignette + o.vignette), sharpness = c(sharpness + o.sharpness),
        mono = (mono + o.mono).coerceIn(0f, 1f), sepia = (sepia + o.sepia).coerceIn(0f, 1f),
        deblur = (deblur + o.deblur).coerceIn(0f, 1f),
        motion = (motion + o.motion).coerceIn(0f, 1f),
        motionAngle = if (o.motion > 0f) o.motionAngle else motionAngle,
    )

    /** Le stesse regolazioni più leggere o più forti (intensità di un filtro). */
    fun scaled(k: Float) = Adjustments(
        exposure * k, brightness * k, contrast * k, highlights * k, shadows * k, saturation * k, vibrance * k,
        warmth * k, tint * k, fade * k, vignette * k, sharpness * k, (mono * k).coerceIn(0f, 1f), (sepia * k).coerceIn(0f, 1f),
        (deblur * k).coerceIn(0f, 1f),
        (motion * k).coerceIn(0f, 1f), motionAngle,
    )

    private fun c(v: Float) = v.coerceIn(-1f, 1f)
}

/** Filtri pronti: un nome italiano e le regolazioni che applica. */
enum class PhotoFilter(val italian: String, val adjustments: Adjustments) {
    ORIGINAL("Originale", Adjustments()),
    VIVID("Vivace", Adjustments(contrast = 0.15f, saturation = 0.3f, vibrance = 0.2f)),
    WARM("Caldo", Adjustments(warmth = 0.45f, saturation = 0.1f, fade = 0.1f)),
    COOL("Freddo", Adjustments(warmth = -0.4f, tint = -0.05f, contrast = 0.05f)),
    DRAMA("Drammatico", Adjustments(contrast = 0.4f, highlights = -0.3f, shadows = -0.15f, vignette = 0.4f, saturation = -0.1f)),
    VINTAGE("Vintage", Adjustments(fade = 0.45f, warmth = 0.25f, saturation = -0.25f, contrast = -0.1f, vignette = 0.3f)),
    PASTEL("Pastello", Adjustments(fade = 0.35f, brightness = 0.15f, saturation = -0.15f, contrast = -0.2f)),
    NIGHT("Notte", Adjustments(warmth = -0.3f, tint = 0.1f, contrast = 0.2f, shadows = 0.2f, vignette = 0.35f)),
    MONO("Bianco e nero", Adjustments(mono = 1f, contrast = 0.15f)),
    NOIR("Noir", Adjustments(mono = 1f, contrast = 0.5f, vignette = 0.5f, shadows = -0.2f)),
    SEPIA("Seppia", Adjustments(sepia = 1f, fade = 0.15f, vignette = 0.25f)),
}

/** Riquadro in frazioni dell'immagine (0..1). */
data class NRect(val left: Float = 0f, val top: Float = 0f, val right: Float = 1f, val bottom: Float = 1f) {
    val width get() = right - left
    val height get() = bottom - top
    val isFull get() = left <= 0f && top <= 0f && right >= 1f && bottom >= 1f
}

/** Calcoli del riquadro di ritaglio mentre l'utente lo trascina (tutto in frazioni 0..1). */
object CropMath {
    const val MIN_SIZE = 0.08f

    /** Sposta il riquadro intero senza farlo uscire dall'immagine. */
    fun move(r: NRect, dx: Float, dy: Float): NRect {
        val nx = (r.left + dx).coerceIn(0f, 1f - r.width)
        val ny = (r.top + dy).coerceIn(0f, 1f - r.height)
        return NRect(nx, ny, nx + r.width, ny + r.height)
    }

    /**
     * Trascina un angolo (0 = in alto a sinistra, 1 = in alto a destra, 2 = in basso a destra,
     * 3 = in basso a sinistra); l'angolo opposto resta fermo. Con [aspect] (larghezza/altezza in frazioni)
     * le proporzioni restano bloccate.
     */
    fun resize(r: NRect, corner: Int, dx: Float, dy: Float, aspect: Float? = null): NRect {
        val left = corner == 0 || corner == 3
        val top = corner == 0 || corner == 1
        val ax = if (left) r.right else r.left
        val ay = if (top) r.bottom else r.top
        val cx = ((if (left) r.left else r.right) + dx).coerceIn(0f, 1f)
        val cy = ((if (top) r.top else r.bottom) + dy).coerceIn(0f, 1f)
        var w = (if (left) ax - cx else cx - ax).coerceAtLeast(MIN_SIZE)
        var h = (if (top) ay - cy else cy - ay).coerceAtLeast(MIN_SIZE)
        if (aspect != null) {
            if (w / h > aspect) h = w / aspect else w = h * aspect
            val maxW = if (left) ax else 1f - ax
            val maxH = if (top) ay else 1f - ay
            val k = minOf(1f, maxW / w, maxH / h)
            w *= k; h *= k
        } else {
            w = w.coerceAtMost(if (left) ax else 1f - ax)
            h = h.coerceAtMost(if (top) ay else 1f - ay)
        }
        val l = if (left) ax - w else ax
        val t = if (top) ay - h else ay
        return NRect(l, t, l + w, t + h)
    }
}

/** Maschera del soggetto: per ogni pixel quanto è "soggetto" (1) o "sfondo" (0). */
class Mask(val width: Int, val height: Int, val values: FloatArray) {
    init { require(values.size == width * height) }
}

/**
 * Elaborazione delle immagini su pixel ARGB (un Int per pixel), senza dipendenze da Android:
 * così si può provare con i test e funziona uguale sull'anteprima e sul salvataggio.
 */
object ImageOps {

    /** Applica le regolazioni ai pixel (in un nuovo array). */
    fun adjust(input: IntArray, w: Int, h: Int, a: Adjustments): IntArray {
        if (a.isIdentity) return input.copyOf()
        // la sfocatura si corregge per prima, sui dettagli originali
        var src = if (a.motion > 0f) motionDeblur(input, w, h, a.motion, a.motionAngle) else input
        if (a.deblur > 0f) src = deblur(src, w, h, a.deblur)
        if (a.copy(deblur = 0f, motion = 0f, motionAngle = 0f).isIdentity) return if (src === input) input.copyOf() else src
        val out = IntArray(src.size)
        val expMul = 2f.pow(a.exposure * 1.5f)
        val gamma = 1f / (1f + a.brightness * 0.6f).coerceAtLeast(0.2f)
        val contrastK = tan(((a.contrast * 0.8f + 1f) * Math.PI / 4).toFloat())
        val warmR = 1f + a.warmth * 0.12f
        val warmB = 1f - a.warmth * 0.12f
        val tintG = 1f - a.tint * 0.1f
        val fadeLift = a.fade * 0.18f
        val cx = (w - 1) / 2f
        val cy = (h - 1) / 2f
        val maxD = sqrt(cx * cx + cy * cy).coerceAtLeast(1f)
        for (y in 0 until h) {
            val row = y * w
            for (x in 0 until w) {
                val p = src[row + x]
                var r = ((p shr 16) and 0xFF) / 255f
                var g = ((p shr 8) and 0xFF) / 255f
                var b = (p and 0xFF) / 255f

                // esposizione e luminosità
                if (a.exposure != 0f) { r *= expMul; g *= expMul; b *= expMul }
                if (a.brightness != 0f) {
                    r = clamp01(r).pow(gamma); g = clamp01(g).pow(gamma); b = clamp01(b).pow(gamma)
                }
                // luci e ombre (sulla luminanza)
                if (a.highlights != 0f || a.shadows != 0f) {
                    val l = luma(r, g, b)
                    val sh = clamp01(1f - l / 0.5f).let { it * it }
                    val hi = clamp01((l - 0.5f) / 0.5f).let { it * it }
                    val nl = l + a.shadows * 0.35f * sh + a.highlights * 0.3f * hi
                    if (l > 0.001f) {
                        val k = nl / l
                        r *= k; g *= k; b *= k
                    } else if (nl > 0f) {
                        r = nl; g = nl; b = nl
                    }
                }
                // contrasto
                if (a.contrast != 0f) {
                    r = (r - 0.5f) * contrastK + 0.5f
                    g = (g - 0.5f) * contrastK + 0.5f
                    b = (b - 0.5f) * contrastK + 0.5f
                }
                // temperatura e tinta
                if (a.warmth != 0f) { r *= warmR; b *= warmB }
                if (a.tint != 0f) g *= tintG
                // saturazione e vividezza
                if (a.saturation != 0f || a.vibrance != 0f) {
                    val l = luma(r, g, b)
                    val mx = max(r, max(g, b))
                    val mn = min(r, min(g, b))
                    val sat = if (mx > 0f) (mx - mn) / mx else 0f
                    val k = 1f + a.saturation + a.vibrance * (1f - sat)
                    r = l + (r - l) * k; g = l + (g - l) * k; b = l + (b - l) * k
                }
                // bianco e nero, seppia
                if (a.mono > 0f || a.sepia > 0f) {
                    val l = luma(r, g, b)
                    val m = max(a.mono, a.sepia)
                    var tr = l; var tg = l; var tb = l
                    if (a.sepia > 0f) {
                        tr = l * (1f + 0.25f * a.sepia); tg = l * (1f + 0.05f * a.sepia); tb = l * (1f - 0.2f * a.sepia)
                    }
                    r += (tr - r) * m; g += (tg - g) * m; b += (tb - b) * m
                }
                // sbiadito (neri sollevati)
                if (fadeLift != 0f) {
                    r = fadeLift + r * (1f - fadeLift); g = fadeLift + g * (1f - fadeLift); b = fadeLift + b * (1f - fadeLift)
                }
                // vignettatura
                if (a.vignette != 0f) {
                    val dx = x - cx
                    val dy = y - cy
                    val d = sqrt(dx * dx + dy * dy) / maxD
                    val t = smoothstep(0.45f, 1.05f, d)
                    val k = 1f - a.vignette * 0.65f * t
                    r *= k; g *= k; b *= k
                }
                out[row + x] = (p and -0x1000000) or (to255(r) shl 16) or (to255(g) shl 8) or to255(b)
            }
        }
        if (a.sharpness != 0f) return sharpen(out, w, h, a.sharpness)
        return out
    }

    /**
     * Correzione della sfocatura con deconvoluzione di Richardson-Lucy: stima come era la foto
     * prima di essere sfocata (sfocatura "a disco/gaussiana" tipica di fuori fuoco e piccoli movimenti).
     * Lavora sulla luminanza, così i colori non si riempiono di disturbi. [strength] 0..1.
     * La grandezza della sfocatura è proporzionale alla foto, quindi anteprima e salvataggio coincidono.
     */
    fun deblur(src: IntArray, w: Int, h: Int, strength: Float): IntArray {
        if (strength <= 0f || w < 3 || h < 3) return src.copyOf()
        val s = strength.coerceIn(0f, 1f)
        val sigma = ((0.7f + 2.6f * s) * max(w, h) / 1440f).coerceAtLeast(0.5f)
        val iterations = 5 + (s * 9).toInt()
        val n = w * h
        val lum = FloatArray(n)
        for (i in 0 until n) {
            val p = src[i]
            lum[i] = (((p shr 16) and 0xFF) * 0.299f + ((p shr 8) and 0xFF) * 0.587f + (p and 0xFF) * 0.114f) / 255f + 0.004f
        }
        val est = lum.copyOf()
        val ratio = FloatArray(n)
        repeat(iterations) {
            val conv = gaussianF(est, w, h, sigma)
            parallelChunks(n) { a, b -> for (i in a until b) ratio[i] = lum[i] / max(conv[i], 0.004f) }
            val corr = gaussianF(ratio, w, h, sigma)
            val e = est
            parallelChunks(n) { a, b ->
                // freno: niente correzioni estreme (evita aloni e grana)
                for (i in a until b) e[i] = (e[i] * corr[i].coerceIn(0.6f, 1.6f)).coerceIn(0f, 1.3f)
            }
        }
        val out = IntArray(n)
        for (i in 0 until n) {
            val p = src[i]
            val delta = ((est[i] - lum[i]) * 255f).coerceIn(-90f, 90f)
            val r = (((p shr 16) and 0xFF) + delta).toInt().coerceIn(0, 255)
            val g = (((p shr 8) and 0xFF) + delta).toInt().coerceIn(0, 255)
            val b = ((p and 0xFF) + delta).toInt().coerceIn(0, 255)
            out[i] = (p and -0x1000000) or (r shl 16) or (g shl 8) or b
        }
        return out
    }

    /**
     * Correzione del mosso: la foto è "strisciata" lungo la direzione [angleDeg]
     * (0° = orizzontale, 90° = verticale, 45° = in diagonale verso il basso a destra).
     * Si ruota la foto in modo che il mosso diventi orizzontale, si applica Richardson-Lucy con una
     * sfocatura a segmento (veloce) e si riporta indietro. [amount] 0..1 = lunghezza del mosso.
     */
    fun motionDeblur(src: IntArray, w: Int, h: Int, amount: Float, angleDeg: Float): IntArray {
        if (amount <= 0f || w < 3 || h < 3) return src.copyOf()
        val a = amount.coerceIn(0f, 1f)
        val length = ((2f + 28f * a) * max(w, h) / 1440f).coerceAtLeast(2f)
        val radius = max(1, Math.round(length / 2))
        val iterations = 6 + (a * 8).toInt()
        val n = w * h
        val lum = FloatArray(n)
        for (i in 0 until n) {
            val p = src[i]
            lum[i] = (((p shr 16) and 0xFF) * 0.299f + ((p shr 8) and 0xFF) * 0.587f + (p and 0xFF) * 0.114f) / 255f + 0.004f
        }
        val rad = Math.toRadians(angleDeg.toDouble())
        val c = cos(rad).toFloat()
        val s = sin(rad).toFloat()
        // dimensioni della foto ruotata (riquadro che la contiene tutta)
        val rw = (abs(w * c) + abs(h * s)).toInt() + 2
        val rh = (abs(w * s) + abs(h * c)).toInt() + 2
        val cxs = (w - 1) / 2f; val cys = (h - 1) / 2f
        val cxr = (rw - 1) / 2f; val cyr = (rh - 1) / 2f
        // nella foto ruotata, l'asse x corrisponde alla direzione (cos, sin) della foto originale
        val obs = FloatArray(rw * rh)
        parallelChunks(rh) { y0, y1 ->
            for (y in y0 until y1) for (x in 0 until rw) {
                val qx = x - cxr; val qy = y - cyr
                obs[y * rw + x] = bilinear(lum, w, h, cxs + c * qx - s * qy, cys + s * qx + c * qy)
            }
        }
        val est = obs.copyOf()
        val ratio = FloatArray(obs.size)
        val conv = FloatArray(obs.size)
        val corr = FloatArray(obs.size)
        repeat(iterations) {
            boxLineF(est, conv, rw, rh, radius, horizontal = true)
            parallelChunks(obs.size) { i0, i1 -> for (i in i0 until i1) ratio[i] = obs[i] / max(conv[i], 0.004f) }
            boxLineF(ratio, corr, rw, rh, radius, horizontal = true)
            parallelChunks(obs.size) { i0, i1 ->
                for (i in i0 until i1) est[i] = (est[i] * corr[i].coerceIn(0.6f, 1.6f)).coerceIn(0f, 1.3f)
            }
        }
        val out = IntArray(n)
        parallelChunks(h) { y0, y1 ->
            for (y in y0 until y1) for (x in 0 until w) {
                val px = x - cxs; val py = y - cys
                val v = bilinear(est, rw, rh, cxr + c * px + s * py, cyr - s * px + c * py)
                val i = y * w + x
                val p = src[i]
                val delta = ((v - lum[i]) * 255f).coerceIn(-90f, 90f)
                val r = (((p shr 16) and 0xFF) + delta).toInt().coerceIn(0, 255)
                val g = (((p shr 8) and 0xFF) + delta).toInt().coerceIn(0, 255)
                val b = ((p and 0xFF) + delta).toInt().coerceIn(0, 255)
                out[i] = (p and -0x1000000) or (r shl 16) or (g shl 8) or b
            }
        }
        return out
    }

    /** Valore interpolato in un punto qualunque (fuori dai bordi si usa il bordo più vicino). */
    private fun bilinear(src: FloatArray, w: Int, h: Int, x: Float, y: Float): Float {
        val fx = x.coerceIn(0f, (w - 1).toFloat())
        val fy = y.coerceIn(0f, (h - 1).toFloat())
        val x0 = fx.toInt(); val y0 = fy.toInt()
        val x1 = min(x0 + 1, w - 1); val y1 = min(y0 + 1, h - 1)
        val tx = fx - x0; val ty = fy - y0
        val top = src[y0 * w + x0] * (1 - tx) + src[y0 * w + x1] * tx
        val bottom = src[y1 * w + x0] * (1 - tx) + src[y1 * w + x1] * tx
        return top * (1 - ty) + bottom * ty
    }

    /** Sfocatura gaussiana veloce su valori decimali (tre passaggi a box per direzione). */
    fun gaussianF(src: FloatArray, w: Int, h: Int, sigma: Float): FloatArray {
        val boxes = boxesForGauss(sigma, 3)
        var a = src.copyOf()
        var b = FloatArray(src.size)
        for (r in boxes) {
            boxLineF(a, b, w, h, r, horizontal = true)
            boxLineF(b, a, w, h, r, horizontal = false)
        }
        return a
    }

    /** Raggi di [n] sfocature a box che insieme approssimano una gaussiana di deviazione [sigma]. */
    internal fun boxesForGauss(sigma: Float, n: Int): IntArray {
        val wIdeal = sqrt(12.0 * sigma * sigma / n + 1)
        var wl = kotlin.math.floor(wIdeal).toInt()
        if (wl % 2 == 0) wl--
        val wu = wl + 2
        val mIdeal = (12.0 * sigma * sigma - n * wl * wl - 4.0 * n * wl - 3.0 * n) / (-4.0 * wl - 4)
        val m = Math.round(mIdeal).toInt()
        return IntArray(n) { i -> ((if (i < m) wl else wu) - 1) / 2 }
    }

    private fun boxLineF(src: FloatArray, dst: FloatArray, w: Int, h: Int, radius: Int, horizontal: Boolean) {
        if (radius <= 0) { src.copyInto(dst); return }
        val inv = 1f / (2 * radius + 1)
        if (horizontal) {
            parallelChunks(h) { from, to ->
                for (line in from until to) {
                    val base = line * w
                    val first = src[base]
                    val last = src[base + w - 1]
                    var sum = 0f
                    for (i in -radius..radius) sum += src[base + i.coerceIn(0, w - 1)]
                    for (i in 0 until w) {
                        dst[base + i] = sum * inv
                        val outI = i - radius
                        val inI = i + radius + 1
                        sum += (if (inI < w) src[base + inI] else last) - (if (outI >= 0) src[base + outI] else first)
                    }
                }
            }
        } else {
            // verticale riga per riga (somme per colonna): legge la memoria in ordine, molto più veloce
            parallelChunks(w) { from, to ->
                val n = to - from
                val sum = FloatArray(n)
                for (i in -radius..radius) {
                    val row = i.coerceIn(0, h - 1) * w
                    for (x in 0 until n) sum[x] += src[row + from + x]
                }
                for (y in 0 until h) {
                    val row = y * w
                    for (x in 0 until n) dst[row + from + x] = sum[x] * inv
                    val inRow = minOf(y + radius + 1, h - 1) * w
                    val outRow = maxOf(y - radius, 0) * w
                    for (x in 0 until n) sum[x] += src[inRow + from + x] - src[outRow + from + x]
                }
            }
        }
    }

    /** Divide il lavoro in blocchi e lo esegue su tutti i core del processore. */
    private inline fun parallelChunks(count: Int, crossinline block: (from: Int, to: Int) -> Unit) {
        val cores = Runtime.getRuntime().availableProcessors().coerceIn(1, 8)
        if (count < 64 || cores == 1) { block(0, count); return }
        val chunks = cores * 2
        val size = (count + chunks - 1) / chunks
        java.util.stream.IntStream.range(0, chunks).parallel().forEach { c ->
            val from = c * size
            val to = minOf(count, from + size)
            if (from < to) block(from, to)
        }
    }

    /** Nitidezza: positiva = più definita (maschera di contrasto), negativa = più morbida. */
    fun sharpen(src: IntArray, w: Int, h: Int, amount: Float): IntArray {
        val radius = max(1, max(w, h) / 900)
        val blur = boxBlur(src, w, h, radius)
        val k = if (amount > 0) amount * 1.6f else amount // negativo: va verso la sfocatura
        val out = IntArray(src.size)
        for (i in src.indices) {
            val p = src[i]
            val q = blur[i]
            val r = mixSharp((p shr 16) and 0xFF, (q shr 16) and 0xFF, k)
            val g = mixSharp((p shr 8) and 0xFF, (q shr 8) and 0xFF, k)
            val b = mixSharp(p and 0xFF, q and 0xFF, k)
            out[i] = (p and -0x1000000) or (r shl 16) or (g shl 8) or b
        }
        return out
    }

    private fun mixSharp(v: Int, blurred: Int, k: Float): Int =
        (v + (v - blurred) * k + 0.5f).toInt().coerceIn(0, 255)

    /** Sfocatura a box separabile (veloce); ripetuta 3 volte assomiglia a una gaussiana. */
    fun boxBlur(src: IntArray, w: Int, h: Int, radius: Int): IntArray {
        if (radius <= 0) return src.copyOf()
        val tmp = IntArray(src.size)
        val out = IntArray(src.size)
        blurLine(src, tmp, w, h, radius, horizontal = true)
        blurLine(tmp, out, w, h, radius, horizontal = false)
        return out
    }

    fun gaussianBlur(src: IntArray, w: Int, h: Int, radius: Int): IntArray {
        if (radius <= 0) return src.copyOf()
        val r = max(1, radius / 2)
        return boxBlur(boxBlur(boxBlur(src, w, h, r), w, h, r), w, h, r)
    }

    private fun blurLine(src: IntArray, dst: IntArray, w: Int, h: Int, radius: Int, horizontal: Boolean) {
        val lines = if (horizontal) h else w
        val len = if (horizontal) w else h
        val window = 2 * radius + 1
        for (line in 0 until lines) {
            fun idx(i: Int): Int {
                val c = i.coerceIn(0, len - 1)
                return if (horizontal) line * w + c else c * w + line
            }
            var sa = 0; var sr = 0; var sg = 0; var sb = 0
            for (i in -radius..radius) {
                val p = src[idx(i)]
                sa += (p ushr 24); sr += (p shr 16) and 0xFF; sg += (p shr 8) and 0xFF; sb += p and 0xFF
            }
            for (i in 0 until len) {
                dst[idx(i)] = ((sa / window) shl 24) or ((sr / window) shl 16) or ((sg / window) shl 8) or (sb / window)
                val outP = src[idx(i - radius)]
                val inP = src[idx(i + radius + 1)]
                sa += (inP ushr 24) - (outP ushr 24)
                sr += ((inP shr 16) and 0xFF) - ((outP shr 16) and 0xFF)
                sg += ((inP shr 8) and 0xFF) - ((outP shr 8) and 0xFF)
                sb += (inP and 0xFF) - (outP and 0xFF)
            }
        }
    }

    /**
     * "Migliora automaticamente": guarda luminosità, contrasto e colori della foto
     * e propone regolazioni moderate (non stravolge mai una foto già buona).
     */
    fun autoEnhance(src: IntArray): Adjustments {
        if (src.isEmpty()) return Adjustments()
        val hist = IntArray(256)
        var satSum = 0f
        var rSum = 0L; var bSum = 0L
        val step = max(1, src.size / 200_000)
        var n = 0
        var i = 0
        while (i < src.size) {
            val p = src[i]
            val r = (p shr 16) and 0xFF; val g = (p shr 8) and 0xFF; val b = p and 0xFF
            hist[((r * 299 + g * 587 + b * 114) / 1000).coerceIn(0, 255)]++
            val mx = max(r, max(g, b)); val mn = min(r, min(g, b))
            satSum += if (mx > 0) (mx - mn) / mx.toFloat() else 0f
            rSum += r; bSum += b
            n++
            i += step
        }
        fun percentile(q: Float): Float {
            val target = (n * q).toInt()
            var acc = 0
            for (v in 0..255) { acc += hist[v]; if (acc > target) return v / 255f }
            return 1f
        }
        val p2 = percentile(0.02f)
        val p50 = percentile(0.5f)
        val p98 = percentile(0.98f)
        val meanSat = satSum / n
        val exposure = if (p50 in 0.01f..0.99f) (ln2(0.46f / p50) / 1.5f * 0.6f).coerceIn(-0.35f, 0.5f) else 0f
        val spread = p98 - p2
        val contrast = ((0.8f - spread) * 0.7f).coerceIn(-0.1f, 0.35f)
        val shadows = if (p2 < 0.04f && p50 < 0.4f) 0.25f else 0f
        val highlights = if (p98 > 0.97f) -0.25f else 0f
        val vibrance = if (meanSat < 0.3f) ((0.3f - meanSat) * 1.2f).coerceIn(0f, 0.35f) else 0f
        // dominante di colore (foto troppo calde o troppo fredde)
        val cast = (rSum - bSum).toFloat() / n / 255f
        val warmth = (-cast * 0.6f).coerceIn(-0.2f, 0.2f)
        return Adjustments(
            exposure = round2(exposure), contrast = round2(contrast), shadows = shadows, highlights = highlights,
            vibrance = round2(vibrance), warmth = round2(warmth), sharpness = 0.15f,
        )
    }

    // ---------- Effetti con il soggetto (maschera) ----------

    /** Ridimensiona una maschera (bilineare). */
    fun resizeMask(m: Mask, w: Int, h: Int): Mask {
        if (m.width == w && m.height == h) return m
        val out = FloatArray(w * h)
        val sx = m.width.toFloat() / w
        val sy = m.height.toFloat() / h
        for (y in 0 until h) {
            val fy = ((y + 0.5f) * sy - 0.5f).coerceIn(0f, (m.height - 1).toFloat())
            val y0 = fy.toInt(); val y1 = min(y0 + 1, m.height - 1); val ty = fy - y0
            for (x in 0 until w) {
                val fx = ((x + 0.5f) * sx - 0.5f).coerceIn(0f, (m.width - 1).toFloat())
                val x0 = fx.toInt(); val x1 = min(x0 + 1, m.width - 1); val tx = fx - x0
                val a = m.values[y0 * m.width + x0] * (1 - tx) + m.values[y0 * m.width + x1] * tx
                val b = m.values[y1 * m.width + x0] * (1 - tx) + m.values[y1 * m.width + x1] * tx
                out[y * w + x] = a * (1 - ty) + b * ty
            }
        }
        return Mask(w, h, out)
    }

    /** Ritaglia la parte di maschera corrispondente a un riquadro. */
    fun cropMask(m: Mask, r: NRect): Mask {
        if (r.isFull) return m
        val x0 = (r.left * m.width).toInt().coerceIn(0, m.width - 1)
        val y0 = (r.top * m.height).toInt().coerceIn(0, m.height - 1)
        val w = max(1, (r.width * m.width).toInt()).coerceAtMost(m.width - x0)
        val h = max(1, (r.height * m.height).toInt()).coerceAtMost(m.height - y0)
        val out = FloatArray(w * h)
        for (y in 0 until h) System.arraycopy(m.values, (y0 + y) * m.width + x0, out, y * w, w)
        return Mask(w, h, out)
    }

    /** Sfondo sfocato (effetto ritratto): [strength] 0..1. */
    fun blurBackground(src: IntArray, w: Int, h: Int, mask: Mask, strength: Float): IntArray {
        val m = resizeMask(mask, w, h)
        val radius = max(2, (max(w, h) * 0.02f * strength.coerceIn(0.1f, 1f)).toInt())
        val blurred = gaussianBlur(src, w, h, radius)
        return blend(blurred, src, m.values)
    }

    /** Colore solo sul soggetto, sfondo in bianco e nero. */
    fun colorPop(src: IntArray, w: Int, h: Int, mask: Mask): IntArray {
        val m = resizeMask(mask, w, h)
        val gray = IntArray(src.size) { i ->
            val p = src[i]
            val l = ((((p shr 16) and 0xFF) * 299 + ((p shr 8) and 0xFF) * 587 + (p and 0xFF) * 114) / 1000)
            (p and -0x1000000) or (l shl 16) or (l shl 8) or l
        }
        return blend(gray, src, m.values)
    }

    /** Toglie lo sfondo: trasparente (per PNG) oppure del colore indicato. */
    fun removeBackground(src: IntArray, w: Int, h: Int, mask: Mask, background: Int? = null): IntArray {
        val m = resizeMask(mask, w, h).values
        return IntArray(src.size) { i ->
            val t = smoothstep(0.25f, 0.75f, m[i])
            val p = src[i]
            if (background == null) {
                ((t * ((p ushr 24) and 0xFF)).toInt() shl 24) or (p and 0xFFFFFF)
            } else {
                mixPixel(background, p, t)
            }
        }
    }

    /** Per ogni pixel: [a] dove la maschera è 0, [b] dove è 1. */
    fun blend(a: IntArray, b: IntArray, mask: FloatArray): IntArray = IntArray(a.size) { i ->
        mixPixel(a[i], b[i], smoothstep(0.2f, 0.8f, mask[i]))
    }

    private fun mixPixel(a: Int, b: Int, t: Float): Int {
        if (t <= 0f) return a
        if (t >= 1f) return b
        fun ch(s: Int) = (((a shr s) and 0xFF) * (1 - t) + ((b shr s) and 0xFF) * t + 0.5f).toInt()
        return (ch(24) shl 24) or (ch(16) shl 16) or (ch(8) shl 8) or ch(0)
    }

    // ---------- Geometria ----------

    /**
     * Quanto ingrandire una foto ruotata di [degrees] (raddrizzamento) perché riempia ancora
     * tutto il riquadro senza angoli vuoti.
     */
    fun straightenScale(w: Int, h: Int, degrees: Float): Float {
        val a = Math.toRadians(abs(degrees).toDouble())
        val c = cos(a).toFloat(); val s = sin(a).toFloat()
        val ratio = w.toFloat() / h
        return max(c + s / ratio, c + s * ratio)
    }

    /**
     * Il riquadro di ritaglio più grande con proporzioni [aspect] (larghezza/altezza in pixel),
     * centrato in [r], per un'immagine di proporzioni [imageAspect].
     */
    fun fitAspect(r: NRect, aspect: Float, imageAspect: Float): NRect {
        // in frazioni: larghezza_frazione / altezza_frazione = aspect / imageAspect
        val target = aspect / imageAspect
        var w = r.width
        var h = r.height
        if (w / h > target) w = h * target else h = w / target
        val cx = (r.left + r.right) / 2
        val cy = (r.top + r.bottom) / 2
        var left = cx - w / 2
        var top = cy - h / 2
        left = left.coerceIn(0f, 1f - w)
        top = top.coerceIn(0f, 1f - h)
        return NRect(left, top, left + w, top + h)
    }

    // ---------- Utilità ----------

    fun luma(r: Float, g: Float, b: Float) = 0.299f * r + 0.587f * g + 0.114f * b
    private fun clamp01(v: Float) = v.coerceIn(0f, 1f)
    private fun to255(v: Float) = (v * 255f + 0.5f).toInt().coerceIn(0, 255)
    private fun smoothstep(e0: Float, e1: Float, x: Float): Float {
        val t = clamp01((x - e0) / (e1 - e0))
        return t * t * (3 - 2 * t)
    }
    private fun ln2(v: Float) = (kotlin.math.ln(v.toDouble()) / kotlin.math.ln(2.0)).toFloat()
    private fun round2(v: Float) = Math.round(v * 100) / 100f
}
