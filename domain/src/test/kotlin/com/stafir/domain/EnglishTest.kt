package com.stafir.domain

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.LocalDate
import java.time.ZoneId

/** Ricerca e comandi in inglese, accanto all'italiano. */
class EnglishTest {
    private val zone = ZoneId.of("Europe/Rome")
    private val today = LocalDate.of(2026, 11, 6)
    private val placeList = listOf(
        PlaceFilter(PlaceLevel.CITY, "Roma"), PlaceFilter(PlaceLevel.REGION, "Sicilia"), PlaceFilter(PlaceLevel.COUNTRY, "Italia"),
    )
    private val aliases = PlaceNames.searchAliases.mapNotNull { (en, it) -> placeList.firstOrNull { p -> p.value == it }?.let { en to it } }.toMap()
    private val parser = ItalianQueryParser(PlaceDirectory.of(placeList, aliases), zone, PersonDirectory.of(listOf(PersonFilter(7, "Anna")))) { today }
    private fun ids(q: SearchQuery) = q.concepts.map { it.id }.sorted()

    @After fun reset() { Lang.current = Lang.IT }

    @Test fun englishSearches() {
        var q = parser.parse("dogs at the beach last summer")
        assertEquals(listOf("dog", "sea"), ids(q))
        assertEquals("summer 2026", q.dateRange?.label)
        assertTrue(q.freeText.toString(), q.freeText.isEmpty())

        q = parser.parse("videos from Rome in March 2024")
        assertEquals(MediaTypeFilter.VIDEOS, q.mediaType)
        assertEquals(listOf(PlaceFilter(PlaceLevel.CITY, "Roma")), q.places)
        assertEquals("March 2024", q.dateRange?.label)

        q = parser.parse("the photos from 2025")
        assertEquals("2025", q.dateRange?.label)
        assertTrue(q.freeText.toString(), q.freeText.isEmpty())
        assertEquals(MediaTypeFilter.PHOTOS, q.mediaType)

        q = parser.parse("photos with Anna in Sicily")
        assertEquals(listOf(7L), q.people.map { it.id })
        assertEquals(listOf(PlaceFilter(PlaceLevel.REGION, "Sicilia")), q.places)
        assertEquals(MediaTypeFilter.PHOTOS, q.mediaType)

        q = parser.parse("whatsapp screenshots from the last 3 weeks")
        assertEquals(setOf(Source.WHATSAPP, Source.SCREENSHOT), q.sources)
        assertEquals("last 3 weeks", q.dateRange?.label)

        q = parser.parse("my favorite pictures of cats and puppies")
        assertTrue(q.favoritesOnly)
        assertEquals(listOf("cat", "dog"), ids(q))

        q = parser.parse("receipts from may 2024")
        assertEquals(listOf("receipts"), ids(q)); assertEquals("May 2024", q.dateRange?.label)
        assertEquals("yesterday", parser.parse("selfies yesterday").dateRange?.label)
        assertEquals(listOf("mountain", "sunset"), ids(parser.parse("sunset in the mountains this year")))
        assertEquals("2019–2021", parser.parse("photos from 2019 to 2021").dateRange?.label)
        q = parser.parse("may I see the carbonara")
        assertNull(q.dateRange); assertEquals(listOf("carbonara"), q.freeText)
        assertEquals(listOf("indoor"), ids(parser.parse("living room")))
        assertEquals(listOf(PlaceFilter(PlaceLevel.COUNTRY, "Italia")), parser.parse("photos in Italy").places)
        assertEquals("autumn 2025", parser.parse("last autumn").dateRange?.label)
    }

    @Test fun italianStillWorks() {
        val q = parser.parse("cani al mare l'estate scorsa a Roma")
        assertEquals(listOf("dog", "sea"), ids(q))
        assertEquals(listOf(PlaceFilter(PlaceLevel.CITY, "Roma")), q.places)
        assertEquals("estate 2026", q.dateRange?.label)
        assertEquals("primavera 2026", parser.parse("la scorsa primavera").dateRange?.label)
        assertEquals("inverno 2026", parser.parse("l'inverno scorso").dateRange?.label)
    }

    @Test fun englishCommands() {
        fun p(s: String) = CommandParser.parse(s)
        assertEquals(ActionCommand(Action.CREATE_ALBUM, "Sea", "beach photos"), p("create an album called Sea with beach photos"))
        assertEquals(ActionCommand(Action.ADD_TO_ALBUM, "Trips", "photos of Rome"), p("add the photos of Rome to album Trips"))
        assertEquals(ActionCommand(Action.FAVORITE, null, "dog photos"), p("add the dog photos to favorites"))
        assertEquals(ActionCommand(Action.UNFAVORITE, null, "screenshots"), p("remove screenshots from favorites"))
        assertEquals(ActionCommand(Action.TRASH, null, "screenshots of 2022"), p("move the screenshots of 2022 to the trash"))
        assertEquals(ActionCommand(Action.CREATE_ALBUM, "Trips", "photos from 2025"), p("create an album Trips with the photos from 2025"))
        assertEquals(ActionCommand(Action.CREATE_ALBUM, "Canada", "photos in Canada"), p("create an album Canada with the photos in Canada"))
        assertEquals(ActionCommand(Action.ADD_TO_ALBUM, "Family", "Marco's photos"), p("put Marco's photos in the album Family"))
        assertEquals(ActionCommand(Action.MOVE_TO_FOLDER, "Archive", "screenshots"), p("move the screenshots to the folder Archive"))
        assertEquals(Action.TRASH, p("delete blurry photos")?.action)
        assertEquals(Action.SHARE, p("please share yesterday's photos")?.action)
        assertEquals(ActionCommand(Action.MOVE_TO_FOLDER, "Taxes", "receipts"), p("move the receipts to folder Taxes"))
        assertNull(p("dogs at the beach"))
        assertNull(p("photos of the new year party"))
    }

    @Test fun localization() {
        Lang.current = Lang.EN
        assertEquals("Library", L("Libreria"))
        assertEquals("Album «Sea»: 3 items", L("Album «%s»: %s", "Sea", "3 items"))
        assertEquals("Dogs", Vocabulary.conceptById("dog")!!.name)
        assertEquals("Rome", PlaceNames.display("Roma"))
        assertEquals("Italy", PlaceNames.display("Italia"))
        assertEquals("Camera", Source.CAMERA.localized)
        assertEquals("Create album «Sea»", ActionCommand(Action.CREATE_ALBUM, "Sea", "").title)
        Lang.current = Lang.IT
        assertEquals("Libreria", L("Libreria"))
        assertEquals("Roma", PlaceNames.display("Roma"))
        assertEquals(Lang.EN, Lang.detect("auto", "en"))
        assertEquals(Lang.IT, Lang.detect(null, "it"))
        assertEquals(Lang.IT, Lang.detect("it", "en"))
        assertEquals(Lang.EN, Lang.detect("en", "it"))
    }

    /** Ogni scritta dell'app Android (L("…")) deve avere la traduzione inglese. */
    @Test fun everyUiStringHasEnglish() {
        var root = File("").absoluteFile
        while (!File(root, "settings.gradle.kts").exists()) root = root.parentFile ?: error("progetto non trovato")
        val re = Regex("""\b(?:L|key)\("((?:[^"\\]|\\.)*)"""")
        val missing = linkedSetOf<String>()
        listOf("app/src/main", "domain/src/main", "core/src/main", "ai/src/main").map { File(root, it) }.forEach { dir ->
            dir.walkTopDown().filter { it.extension == "kt" }.forEach { f ->
                re.findAll(f.readText()).forEach { m ->
                    val key = m.groupValues[1].replace("\\\"", "\"").replace("\\$", "$").replace("\\n", "\n")
                    if (Strings.en[key] == null) missing += key
                }
            }
        }
        val dynamic = Action.values().map { it.italian } + Source.values().map { it.italian } + Strings.dynamicKeys
        dynamic.filter { Strings.en[it] == null }.forEach { missing += it }
        assertEquals("Scritte senza inglese:\n" + missing.joinToString("\n"), emptySet<String>(), missing)
    }
}
