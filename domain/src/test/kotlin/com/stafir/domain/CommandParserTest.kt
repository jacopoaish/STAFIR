package com.stafir.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CommandParserTest {

    private fun p(s: String) = CommandParser.parse(s)

    @Test
    fun createAlbum() {
        assertEquals(ActionCommand(Action.CREATE_ALBUM, "Canada", "le foto in Canada"), p("crea un album Canada con le foto in Canada"))
        assertEquals(ActionCommand(Action.CREATE_ALBUM, "Vacanze al mare", "foto del mare 2023"), p("Crea un album chiamato «Vacanze al mare» con foto del mare 2023"))
        assertEquals(ActionCommand(Action.CREATE_ALBUM, "Famiglia", ""), p("crea l'album famiglia"))
        assertEquals(ActionCommand(Action.CREATE_ALBUM, "Viaggi", "i video in Colombia"), p("per favore fai un nuovo album Viaggi con i video in Colombia"))
    }

    @Test
    fun addToAlbum() {
        assertEquals(ActionCommand(Action.ADD_TO_ALBUM, "Famiglia", "le foto di Marco"), p("metti le foto di Marco nell'album Famiglia"))
        assertEquals(ActionCommand(Action.ADD_TO_ALBUM, "Lavoro", "gli scontrini del 2024"), p("aggiungi gli scontrini del 2024 all'album lavoro"))
    }

    @Test
    fun moveToFolder() {
        assertEquals(ActionCommand(Action.MOVE_TO_FOLDER, "Archivio", "gli screenshot del 2022"), p("sposta gli screenshot del 2022 nella cartella Archivio"))
        assertEquals(ActionCommand(Action.MOVE_TO_FOLDER, "Documenti", "gli scontrini"), p("sposta gli scontrini in cartella \"Documenti\""))
    }

    @Test
    fun favorites() {
        assertEquals(ActionCommand(Action.FAVORITE, null, "i selfie in Colombia"), p("aggiungi ai preferiti i selfie in Colombia"))
        assertEquals(ActionCommand(Action.FAVORITE, null, "le foto di Marco"), p("metti tra i preferiti le foto di Marco"))
        assertEquals(ActionCommand(Action.UNFAVORITE, null, "gli screenshot"), p("togli dai preferiti gli screenshot"))
    }

    @Test
    fun trashAndShare() {
        assertEquals(ActionCommand(Action.TRASH, null, "gli screenshot del 2021"), p("elimina gli screenshot del 2021"))
        assertEquals(ActionCommand(Action.TRASH, null, "i video di WhatsApp"), p("cestina i video di WhatsApp"))
        assertEquals(ActionCommand(Action.TRASH, null, "i video di WhatsApp"), p("butta nel cestino i video di WhatsApp"))
        assertEquals(ActionCommand(Action.TRASH, null, "i video di WhatsApp"), p("sposta nel cestino i video di WhatsApp"))
        assertEquals(ActionCommand(Action.SHARE, null, "le foto del mare di agosto"), p("condividi le foto del mare di agosto"))
    }

    @Test
    fun searchesAreNotCommands() {
        assertNull(p("foto del mare 2023"))
        assertNull(p("album di famiglia"))
        assertNull(p("selfie in Canada"))
        assertNull(p(""))
        assertNull(p("crea un carosello con le foto del mare")) // non ancora eseguibile
    }

    @Test
    fun queryWorksWithTheSearchParser() {
        val cmd = p("metti gli screenshot del 2024 nell'album Viaggi")!!
        assertEquals("Viaggi", cmd.target)
        val q = ItalianQueryParser().parse(cmd.query)
        assertEquals(null, q.command)
        assertEquals(setOf(Source.SCREENSHOT), q.sources)
        assertEquals("2024", q.dateRange?.label)
        assertEquals(emptyList<String>(), q.freeText)
    }
}
