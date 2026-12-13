package com.stafir.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class VideoCutsTest {

    @Test
    fun withoutCutsKeepsTheWholeRange() {
        assertEquals(listOf(Span(500, 4000)), VideoCuts.keptSegments(500, 4000, emptyList()))
    }

    @Test
    fun removesMiddlePieces() {
        val kept = VideoCuts.keptSegments(0, 10_000, listOf(Span(6000, 7000), Span(2000, 3000)))
        assertEquals(listOf(Span(0, 2000), Span(3000, 6000), Span(7000, 10_000)), kept)
        assertEquals(8000, kept.sumOf { it.length })
    }

    @Test
    fun overlappingCutsAreMergedAndClipped() {
        val cuts = listOf(Span(1000, 3000), Span(2500, 4000), Span(9000, 12_000), Span(-500, 200))
        assertEquals(listOf(Span(0, 200), Span(1000, 4000), Span(9000, 10_000)), VideoCuts.normalize(0, 10_000, cuts))
        assertEquals(listOf(Span(200, 1000), Span(4000, 9000)), VideoCuts.keptSegments(0, 10_000, cuts))
    }

    @Test
    fun tinyLeftoversAreDropped() {
        // tra il taglio e la fine restano 50 ms: non si tengono
        assertEquals(listOf(Span(0, 1000)), VideoCuts.keptSegments(0, 3000, listOf(Span(1000, 2950))))
        // tutto tolto
        assertEquals(emptyList<Span>(), VideoCuts.keptSegments(0, 3000, listOf(Span(0, 3000))))
    }

    @Test
    fun speedChangesTheFinalLength() {
        val kept = VideoCuts.keptSegments(0, 4000, listOf(Span(1000, 2000)))
        assertEquals(3000, VideoCuts.outputDuration(kept, 1f))
        assertEquals(1500, VideoCuts.outputDuration(kept, 2f))
        assertEquals(6000, VideoCuts.outputDuration(kept, 0.5f))
    }

    @Test
    fun previewSkipsRemovedPieces() {
        val kept = listOf(Span(500, 2000), Span(3000, 4000))
        assertNull(VideoCuts.previewJump(1000, kept))
        assertEquals(500L, VideoCuts.previewJump(0, kept))
        assertEquals(3000L, VideoCuts.previewJump(2000, kept))
        assertEquals(3000L, VideoCuts.previewJump(2500, kept))
        assertEquals(-1L, VideoCuts.previewJump(4000, kept))
        assertEquals(-1L, VideoCuts.previewJump(0, emptyList()))
    }
}
