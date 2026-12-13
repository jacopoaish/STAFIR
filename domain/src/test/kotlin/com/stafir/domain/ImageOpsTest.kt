package com.stafir.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ImageOpsTest {
    private fun rgb(r: Int, g: Int, b: Int) = (0xFF shl 24) or (r shl 16) or (g shl 8) or b
    private fun r(p: Int) = (p shr 16) and 0xFF
    private fun g(p: Int) = (p shr 8) and 0xFF
    private fun b(p: Int) = p and 0xFF
    private fun lum(p: Int) = (r(p) * 299 + g(p) * 587 + b(p) * 114) / 1000
    private fun solid(w: Int, h: Int, c: Int) = IntArray(w * h) { c }

    @Test fun identityKeepsPixels() {
        val px = IntArray(64) { rgb(it * 3, 255 - it * 2, it) }
        assertTrue(px.contentEquals(ImageOps.adjust(px, 8, 8, Adjustments())))
    }

    @Test fun exposureAndBrightnessLighten() {
        val px = solid(4, 4, rgb(80, 80, 80))
        assertTrue(lum(ImageOps.adjust(px, 4, 4, Adjustments(exposure = 0.5f))[0]) > 100)
        assertTrue(lum(ImageOps.adjust(px, 4, 4, Adjustments(brightness = 0.5f))[0]) > 90)
        assertTrue(lum(ImageOps.adjust(px, 4, 4, Adjustments(exposure = -0.5f))[0]) < 60)
    }

    @Test fun contrastSpreadsTones() {
        val px = intArrayOf(rgb(90, 90, 90), rgb(170, 170, 170))
        val out = ImageOps.adjust(px, 2, 1, Adjustments(contrast = 0.6f))
        assertTrue(lum(out[0]) < 90 && lum(out[1]) > 170)
    }

    @Test fun shadowsLiftOnlyDarkTones() {
        val px = intArrayOf(rgb(30, 30, 30), rgb(230, 230, 230))
        val out = ImageOps.adjust(px, 2, 1, Adjustments(shadows = 0.8f))
        assertTrue(lum(out[0]) > 40)
        assertEquals(230, lum(out[1]))
    }

    @Test fun monoAndSaturation() {
        val red = solid(2, 2, rgb(200, 40, 40))
        val mono = ImageOps.adjust(red, 2, 2, Adjustments(mono = 1f))[0]
        assertTrue(kotlin.math.abs(r(mono) - g(mono)) <= 1 && kotlin.math.abs(g(mono) - b(mono)) <= 1)
        val sat = ImageOps.adjust(red, 2, 2, Adjustments(saturation = -1f))[0]
        assertTrue(kotlin.math.abs(r(sat) - b(sat)) <= 1)
        val sepia = ImageOps.adjust(red, 2, 2, Adjustments(sepia = 1f))[0]
        assertTrue(r(sepia) > b(sepia))
    }

    @Test fun warmthShiftsRedAndBlue() {
        val out = ImageOps.adjust(solid(2, 2, rgb(128, 128, 128)), 2, 2, Adjustments(warmth = 1f))[0]
        assertTrue(r(out) > 128 && b(out) < 128)
    }

    @Test fun vignetteDarkensCornersNotCenter() {
        val w = 41; val h = 41
        val out = ImageOps.adjust(solid(w, h, rgb(200, 200, 200)), w, h, Adjustments(vignette = 1f))
        assertEquals(200, lum(out[20 * w + 20]))
        assertTrue(lum(out[0]) < 120)
    }

    @Test fun alphaIsPreserved() {
        val px = intArrayOf((0x40 shl 24) or 0x808080)
        assertEquals(0x40, ImageOps.adjust(px, 1, 1, Adjustments(contrast = 0.5f))[0] ushr 24)
    }

    @Test fun blurSpreadsAndKeepsUniform() {
        val w = 9; val h = 9
        val uniform = solid(w, h, rgb(100, 150, 200))
        assertTrue(uniform.contentEquals(ImageOps.boxBlur(uniform, w, h, 2)))
        val dot = solid(w, h, rgb(0, 0, 0)).also { it[4 * w + 4] = rgb(255, 255, 255) }
        val out = ImageOps.boxBlur(dot, w, h, 1)
        assertTrue(r(out[4 * w + 4]) in 20..40)
        assertTrue(r(out[3 * w + 3]) > 0)
        assertEquals(0, r(out[0]))
    }

    @Test fun sharpenIncreasesEdgeContrast() {
        val w = 10; val h = 1
        val px = IntArray(w) { if (it < 5) rgb(100, 100, 100) else rgb(160, 160, 160) }
        val out = ImageOps.sharpen(px, w, h, 1f)
        assertTrue(r(out[4]) < 100 && r(out[5]) > 160)
    }

    @Test fun autoEnhanceFixesDarkAndFlatPhotos() {
        val dark = IntArray(10_000) { rgb(20 + it % 40, 20 + it % 40, 25 + it % 40) }
        val a = ImageOps.autoEnhance(dark)
        assertTrue(a.exposure > 0.2f)
        val flat = IntArray(10_000) { rgb(110 + it % 30, 110 + it % 30, 110 + it % 30) }
        assertTrue(ImageOps.autoEnhance(flat).contrast > 0.2f)
        val good = IntArray(10_000) { val v = (it * 255 / 9_999); rgb(v, v, v) } // tutta la gamma di toni
        val g = ImageOps.autoEnhance(good)
        assertTrue(kotlin.math.abs(g.exposure) < 0.15f && g.contrast <= 0.05f)
    }

    @Test fun maskEffects() {
        val w = 4; val h = 1
        val px = intArrayOf(rgb(200, 0, 0), rgb(200, 0, 0), rgb(0, 0, 200), rgb(0, 0, 200))
        val mask = Mask(2, 1, floatArrayOf(1f, 0f)) // soggetto a sinistra
        val pop = ImageOps.colorPop(px, w, h, mask)
        assertEquals(px[0], pop[0])
        assertTrue(kotlin.math.abs(r(pop[3]) - b(pop[3])) <= 1)
        val cut = ImageOps.removeBackground(px, w, h, mask)
        assertEquals(0xFF, cut[0] ushr 24)
        assertEquals(0, cut[3] ushr 24)
        val white = ImageOps.removeBackground(px, w, h, mask, background = rgb(255, 255, 255))
        assertEquals(rgb(255, 255, 255), white[3])
    }

    @Test fun maskResizeAndCrop() {
        val m = Mask(2, 2, floatArrayOf(0f, 1f, 0f, 1f))
        val big = ImageOps.resizeMask(m, 4, 4)
        assertEquals(0f, big.values[0], 0.001f)
        assertEquals(1f, big.values[3], 0.001f)
        val right = ImageOps.cropMask(big, NRect(0.5f, 0f, 1f, 1f))
        assertEquals(2, right.width)
        assertTrue(right.values.all { it >= 0.5f })
    }

    @Test fun geometry() {
        assertEquals(1f, ImageOps.straightenScale(400, 300, 0f), 0.0001f)
        assertTrue(ImageOps.straightenScale(400, 300, 10f) > 1.2f)
        // quadrato in una foto 4:3 -> larghezza in frazione = 0.75
        val sq = ImageOps.fitAspect(NRect(), 1f, 4f / 3f)
        assertEquals(0.75f, sq.width, 0.001f)
        assertEquals(1f, sq.height, 0.001f)
        assertEquals(0.125f, sq.left, 0.001f)
        val wide = ImageOps.fitAspect(NRect(), 16f / 9f, 4f / 3f)
        assertEquals(1f, wide.width, 0.001f)
        assertEquals(0.75f, wide.height, 0.001f)
    }

    @Test fun filtersAreDistinctAndNamed() {
        assertEquals(PhotoFilter.entries.size, PhotoFilter.entries.map { it.adjustments }.toSet().size)
        assertTrue(PhotoFilter.ORIGINAL.adjustments.isIdentity)
        assertEquals(1f, (PhotoFilter.MONO.adjustments + Adjustments(mono = 1f)).mono, 0f)
    }

    @Test fun cropDragging() {
        val r = NRect(0.2f, 0.2f, 0.8f, 0.8f)
        assertEquals(NRect(0.4f, 0.4f, 1f, 1f), CropMath.move(r, 0.5f, 0.5f).let { NRect(round(it.left), round(it.top), round(it.right), round(it.bottom)) })
        val bigger = CropMath.resize(r, 2, 0.1f, 0.05f)
        assertEquals(0.2f, bigger.left, 0.0001f)
        assertEquals(0.9f, bigger.right, 0.0001f)
        assertEquals(0.85f, bigger.bottom, 0.0001f)
        val tiny = CropMath.resize(r, 0, 0.9f, 0.9f)
        assertTrue(tiny.width >= CropMath.MIN_SIZE - 0.0001f)
        val square = CropMath.resize(r, 2, 0.15f, 0f, aspect = 1f)
        assertEquals(square.width, square.height, 0.0001f)
        assertEquals(0.2f, square.left, 0.0001f)
        assertTrue(square.right <= 1f && square.bottom <= 1f)
        val strong = PhotoFilter.VIVID.adjustments.scaled(0.5f)
        assertEquals(PhotoFilter.VIVID.adjustments.saturation / 2, strong.saturation, 0.0001f)
    }

    private fun round(v: Float) = Math.round(v * 1000) / 1000f

    @Test fun deblurRestoresEdges() {
        val w = 1440; val h = 12 // larghezza tipica dell'anteprima: la correzione è proporzionale alla foto
        val sharp = IntArray(w * h) { i -> if (i % w < 720) rgb(60, 60, 60) else rgb(190, 190, 190) }
        val blurred = ImageOps.gaussianBlur(sharp, w, h, 6)
        val fixed = ImageOps.deblur(blurred, w, h, 1f)
        fun edge(px: IntArray) = lum(px[6 * w + 722]) - lum(px[6 * w + 717])
        assertTrue("bordo più netto: ${edge(blurred)} -> ${edge(fixed)}", edge(fixed) > edge(blurred) + 10)
        // zone uniformi restano uguali
        val flat = IntArray(w * h) { rgb(120, 130, 140) }
        val same = ImageOps.deblur(flat, w, h, 1f)
        assertTrue(same.all { kotlin.math.abs(lum(it) - lum(flat[0])) <= 2 })
        // attraverso adjust, e i colori non si invertono
        val viaAdjust = ImageOps.adjust(blurred, w, h, Adjustments(deblur = 1f))
        assertTrue(viaAdjust.contentEquals(fixed))
        assertTrue(ImageOps.boxesForGauss(3f, 3).all { it >= 1 })
    }

    @Test fun gaussianFKeepsMean() {
        val w = 30; val h = 30
        val src = FloatArray(w * h) { if (it == 15 * w + 15) 90f else 0f }
        val out = ImageOps.gaussianF(src, w, h, 2f)
        assertEquals(90f, out.sum(), 0.5f)
        assertTrue(out[15 * w + 15] < 90f && out[15 * w + 17] > 0f)
    }

    /** Mosso in diagonale: la correzione nella direzione giusta deve funzionare meglio di quella sbagliata. */
    @Test fun motionDeblurFollowsDirection() {
        val w = 480; val h = 480 // a 1/3 della scala dell'anteprima: mosso di intensità 1 = ~10 px
        val sharp = IntArray(w * h) { i ->
            val x = i % w; val y = i / w
            if ((x / 40 + y / 40) % 2 == 0) rgb(50, 50, 50) else rgb(200, 200, 200) // scacchiera
        }
        // mosso lungo 45° (verso il basso a destra), segmento di 11 pixel
        val a = Math.toRadians(45.0)
        val blurred = IntArray(w * h) { i ->
            val x = i % w; val y = i / w
            var sum = 0
            for (k in -5..5) {
                val sx = (x + k * kotlin.math.cos(a)).roundToIntC(w)
                val sy = (y + k * kotlin.math.sin(a)).roundToIntC(h)
                sum += lum(sharp[sy * w + sx])
            }
            val v = sum / 11
            rgb(v, v, v)
        }
        fun error(px: IntArray): Long {
            var e = 0L
            for (y in 60 until h - 60) for (x in 60 until w - 60) e += kotlin.math.abs(lum(px[y * w + x]) - lum(sharp[y * w + x]))
            return e
        }
        val right = ImageOps.motionDeblur(blurred, w, h, 1f, 45f)
        val wrong = ImageOps.motionDeblur(blurred, w, h, 1f, 135f)
        assertTrue("giusta ${error(right)} < mossa ${error(blurred)}", error(right) < error(blurred) * 0.92)
        assertTrue("giusta ${error(right)} < sbagliata ${error(wrong)}", error(right) < error(wrong))
        val horizontal = ImageOps.motionDeblur(blurred, w, h, 1f, 0f)
        assertTrue("giusta ${error(right)} < orizzontale ${error(horizontal)}", error(right) < error(horizontal))
        // senza mosso non cambia nulla; tramite adjust si applica
        assertTrue(ImageOps.motionDeblur(blurred, w, h, 0f, 45f).contentEquals(blurred))
        assertTrue(ImageOps.adjust(blurred, w, h, Adjustments(motion = 1f, motionAngle = 45f)).contentEquals(right))
    }

    private fun Double.roundToIntC(max: Int) = Math.round(this).toInt().coerceIn(0, max - 1)
}
