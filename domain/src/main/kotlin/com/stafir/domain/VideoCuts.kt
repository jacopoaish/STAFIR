package com.stafir.domain

/** Un tratto di video in millisecondi, [startMs, endMs). */
data class Span(val startMs: Long, val endMs: Long) {
    val length: Long get() = (endMs - startMs).coerceAtLeast(0)
    operator fun contains(ms: Long) = ms in startMs until endMs
}

/**
 * La logica del montaggio di un video: si tiene il tratto [start, end] e si tolgono
 * i pezzi in mezzo ([cuts]); il risultato può essere accelerato o rallentato.
 */
object VideoCuts {

    /** I pezzi più corti di così non valgono la pena (né da tenere né da togliere). */
    const val MIN_PIECE_MS = 100L

    /** Unisce i tagli che si sovrappongono e li tiene dentro [start, end]. */
    fun normalize(start: Long, end: Long, cuts: List<Span>): List<Span> {
        val sorted = cuts.map { Span(it.startMs.coerceIn(start, end), it.endMs.coerceIn(start, end)) }
            .filter { it.length >= MIN_PIECE_MS }
            .sortedBy { it.startMs }
        val out = mutableListOf<Span>()
        for (c in sorted) {
            val last = out.lastOrNull()
            if (last != null && c.startMs <= last.endMs) out[out.lastIndex] = Span(last.startMs, maxOf(last.endMs, c.endMs))
            else out += c
        }
        return out
    }

    /** I pezzi che restano, in ordine. I resti troppo corti vengono scartati. */
    fun keptSegments(start: Long, end: Long, cuts: List<Span>): List<Span> {
        if (end - start <= 0) return emptyList()
        val out = mutableListOf<Span>()
        var from = start
        for (c in normalize(start, end, cuts)) {
            if (c.startMs - from >= MIN_PIECE_MS) out += Span(from, c.startMs)
            from = c.endMs
        }
        if (end - from >= MIN_PIECE_MS) out += Span(from, end)
        return out
    }

    /** Durata finale del video montato alla velocità [speed]. */
    fun outputDuration(segments: List<Span>, speed: Float): Long =
        (segments.sumOf { it.length } / speed.toDouble()).toLong()

    /**
     * Durante l'anteprima: dove deve stare il lettore se si trova in [positionMs].
     * Restituisce null se va bene così, la posizione a cui saltare se è in un pezzo tolto
     * (o prima dell'inizio), oppure -1 se il montaggio è finito.
     */
    fun previewJump(positionMs: Long, segments: List<Span>): Long? {
        if (segments.isEmpty()) return -1
        if (segments.any { positionMs in it }) return null
        val next = segments.firstOrNull { it.startMs > positionMs } ?: return -1
        return next.startMs
    }
}
