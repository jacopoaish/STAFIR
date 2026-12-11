package com.stafir.core.db

import android.content.Context
import androidx.room.Room
import androidx.sqlite.db.SupportSQLiteDatabase
import androidx.test.core.app.ApplicationProvider
import com.stafir.core.search.SearchSqlBuilder
import com.stafir.domain.FaceMath
import com.stafir.domain.ItalianQueryParser
import com.stafir.domain.PersonDirectory
import com.stafir.domain.PersonFilter
import com.stafir.domain.PlaceDirectory
import com.stafir.domain.SearchQuery
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.time.ZoneId

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class FaceAndMigrationTest {
    private val ctx = ApplicationProvider.getApplicationContext<Context>()

    private fun media(id: Long) = MediaEntity(
        id = id, isVideo = false, displayName = "IMG_$id.jpg", relativePath = "DCIM/Camera/", bucketName = "Camera",
        mimeType = "image/jpeg", sizeBytes = 1000, width = 100, height = 100, durationMs = 0, dateTaken = id * 1000,
        dateModified = id, generation = id, isFavorite = false, source = "CAMERA", analysisState = 1,
    )

    private fun vec(seed: Int) = FaceMath.normalize(FloatArray(128) { ((it * 31 + seed * 17) % 13 - 6).toFloat() })

    @Test fun peopleSearchAndMerge() = runBlocking {
        val db = Room.inMemoryDatabaseBuilder(ctx, StafirDatabase::class.java).allowMainThreadQueries().build()
        val md = db.mediaDao(); val fd = db.faceDao()
        md.insertAll(listOf(media(1), media(2), media(3)))
        val marco = fd.insertPerson(PersonEntity(name = "Marco", centroid = FaceMath.toBytes(vec(1)), faceCount = 2, coverFaceId = null, hidden = false, updatedAt = 0))
        val anna = fd.insertPerson(PersonEntity(name = null, centroid = FaceMath.toBytes(vec(2)), faceCount = 1, coverFaceId = null, hidden = false, updatedAt = 0))
        fun face(m: Long, p: Long?) = FaceEntity(mediaId = m, frameMs = -1, boxLeft = .1f, boxTop = .1f, boxRight = .3f, boxBottom = .3f,
            embedding = FaceMath.toBytes(vec(p?.toInt() ?: 0)), quality = 1f, personId = p, confirmed = false, rejectedPersonId = null)
        val f1 = fd.insertFace(face(1, marco)); fd.insertFace(face(2, marco)); fd.insertFace(face(2, anna)); fd.insertFace(face(3, anna))
        fd.updatePersonStats(marco, FaceMath.toBytes(vec(1)), 2, f1)

        val parser = ItalianQueryParser(PlaceDirectory.EMPTY, ZoneId.of("Europe/Rome"), PersonDirectory.of(listOf(PersonFilter(marco, "Marco"))))
        assertEquals(2, md.countRaw(SearchSqlBuilder.count(parser.parse("Marco"), .6f)))
        val both = SearchQuery(people = listOf(PersonFilter(marco, "Marco"), PersonFilter(anna, "Anna")))
        assertEquals(1, md.countRaw(SearchSqlBuilder.count(both, .6f)))

        val people = fd.people(minFaces = 2).first()
        assertEquals("Marco", people.first().name)
        assertEquals(1L, people.first().coverMediaId)
        assertEquals(2, people.first().mediaCount)
        assertEquals(listOf("Marco"), fd.namedPeople().map { it.name })
        assertEquals(listOf("Marco", null), fd.facesWithPerson(2).map { it.personName }.sortedBy { it ?: "~" })

        fd.mergePersons(marco, anna)
        assertNull(fd.person(anna))
        assertEquals(4, fd.facesOfPerson(marco).size)
        assertEquals(3, md.countRaw(SearchSqlBuilder.count(parser.parse("Marco"), .6f)))

        md.deleteCompletely(listOf(3L))
        assertEquals(3, fd.facesOfPerson(marco).size)
        db.close()
    }

    @Test fun pendingIncludesFaceBackfill() = runBlocking {
        val db = Room.inMemoryDatabaseBuilder(ctx, StafirDatabase::class.java).allowMainThreadQueries().build()
        val md = db.mediaDao()
        md.insertAll(listOf(media(1), media(2), media(3).copy(analysisState = 0)))
        assertEquals(1, md.pendingCount(includeVideos = true))
        assertEquals(3, md.pendingCount(includeVideos = true, facesVersion = 1))
        assertEquals(2, md.facesPendingCount(1, true))
        db.faceDao().setFacesVersion(1, 1)
        assertEquals(2, md.pendingCount(includeVideos = true, facesVersion = 1))
        assertEquals(setOf(2L, 3L), md.pendingBatch(10, true, 1).map { it.id }.toSet())
        db.close()
    }

    /** Selfie: etichetta "selfie" oppure un volto grande e vicino; combinabile con altri concetti (selfie al mare). */
    @Test fun selfiesFromFacesAndCombinedConcepts() = runBlocking {
        val db = Room.inMemoryDatabaseBuilder(ctx, StafirDatabase::class.java).allowMainThreadQueries().build()
        val md = db.mediaDao(); val fd = db.faceDao()
        md.insertAll(listOf(media(1), media(2), media(3), media(4), media(5).copy(source = "SCREENSHOT")))
        fun face(m: Long, size: Float) = FaceEntity(mediaId = m, frameMs = -1, boxLeft = .3f, boxTop = .2f, boxRight = .3f + size, boxBottom = .2f + size,
            embedding = FaceMath.toBytes(vec(1)), quality = 1f, personId = null, confirmed = false, rejectedPersonId = null)
        fd.insertFace(face(1, .4f))                          // volto grande: selfie
        repeat(6) { fd.insertFace(face(2, .4f)) }            // foto di gruppo: no
        fd.insertFace(face(3, .1f))                          // volto piccolo e lontano: no
        md.insertLabels(listOf(MediaLabelEntity(4, "selfie", .8f, "t")))  // riconosciuto dalla scena
        fd.insertFace(face(5, .5f))                          // screenshot: no
        md.insertLabels(listOf(MediaLabelEntity(1, "beach", .9f, "t"), MediaLabelEntity(3, "beach", .9f, "t")))
        val parser = ItalianQueryParser(PlaceDirectory.EMPTY, ZoneId.of("Europe/Rome"))
        assertEquals(setOf(1L, 4L), md.idsRaw(SearchSqlBuilder.ids(parser.parse("selfie"), .6f)).map { it.id }.toSet())
        assertEquals(listOf(1L), md.idsRaw(SearchSqlBuilder.ids(parser.parse("selfie col mare dietro"), .6f)).map { it.id })
        db.close()
    }

    /** Lettura del testo: solo foto con testo (documenti, screenshot), poi ricercabili come scontrini e per parola. */
    @Test fun ocrBackfillAndReceiptSearch() = runBlocking {
        val db = Room.inMemoryDatabaseBuilder(ctx, StafirDatabase::class.java).allowMainThreadQueries().build()
        val md = db.mediaDao()
        md.insertAll(listOf(media(1), media(2), media(3).copy(source = "SCREENSHOT"), media(4).copy(isVideo = true)))
        md.insertLabels(listOf(MediaLabelEntity(1, "paper", .7f, "t"), MediaLabelEntity(2, "sky", .9f, "t"), MediaLabelEntity(4, "paper", .7f, "t")))
        md.insertFts(MediaFtsEntity(1, "carta foto"))
        val text = com.stafir.domain.Vocabulary.textLikeLabels.toList()
        assertEquals(0, md.pendingCount(includeVideos = true))
        assertEquals(2, md.pendingCount(includeVideos = true, ocrVersion = 1, textLabels = text))
        assertEquals(2, md.ocrPendingCount(1, text))
        assertEquals(setOf(1L, 3L), md.pendingBatch(10, true, 0, 1, text).map { it.id }.toSet())
        md.saveOcr(1, listOf(MediaLabelEntity(1, com.stafir.domain.Vocabulary.RECEIPT_OCR, .9f, "ocr")), "ESSELUNGA TOTALE 12,50", 1)
        md.setOcrVersion(3, 1)
        assertEquals(0, md.pendingCount(includeVideos = true, ocrVersion = 1, textLabels = text))
        val parser = ItalianQueryParser(PlaceDirectory.EMPTY, ZoneId.of("Europe/Rome"))
        assertEquals(listOf(1L), md.idsRaw(SearchSqlBuilder.ids(parser.parse("scontrini"), .6f)).map { it.id })
        assertEquals(listOf(1L), md.idsRaw(SearchSqlBuilder.ids(parser.parse("esselunga"), .6f)).map { it.id })
        assertEquals("carta foto ESSELUNGA TOTALE 12,50", md.ftsContent(1)) // il testo letto si aggiunge, non sostituisce
        db.close()
    }

    /** Intestazioni per mese della griglia e "seleziona tutto / il mese". */
    @Test fun monthsAndIdsForGrid() = runBlocking {
        val db = Room.inMemoryDatabaseBuilder(ctx, StafirDatabase::class.java).allowMainThreadQueries().build()
        val md = db.mediaDao()
        fun at(y: Int, m: Int, d: Int) = java.time.LocalDateTime.of(y, m, d, 12, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        md.insertAll(
            listOf(
                media(1).copy(dateTaken = at(2024, 8, 15)),
                media(2).copy(dateTaken = at(2024, 7, 10)),
                media(3).copy(dateTaken = at(2024, 7, 20)),
                media(4).copy(dateTaken = at(2023, 12, 25), isVideo = true),
            ),
        )
        val all = SearchQuery()
        assertEquals(
            listOf(MonthCount("2024-08", 1), MonthCount("2024-07", 2), MonthCount("2023-12", 1)),
            md.monthsRaw(SearchSqlBuilder.months(all, 0.6f)),
        )
        assertEquals(4, md.idsRaw(SearchSqlBuilder.ids(all, 0.6f)).size)
        assertEquals(setOf(2L, 3L), md.idsRaw(SearchSqlBuilder.ids(all, 0.6f, "2024-07")).map { it.id }.toSet())
        val videos = SearchQuery(mediaType = com.stafir.domain.MediaTypeFilter.VIDEOS)
        assertEquals(listOf(MonthCount("2023-12", 1)), md.monthsRaw(SearchSqlBuilder.months(videos, 0.6f)))
        assertEquals(listOf(IdKind(4, true)), md.idsRaw(SearchSqlBuilder.ids(videos, 0.6f, "2023-12")))
        assertTrue(md.idsRaw(SearchSqlBuilder.ids(videos, 0.6f, "2024-07")).isEmpty())
        db.close()
    }

    /** Un database della versione 2 (Fase 1) viene aggiornato senza perdere i file già analizzati. */
    @Test fun migrationFrom2KeepsData() {
        val name = "migr_test.db"
        ctx.deleteDatabase(name)
        // 1) crea il database alla versione attuale e lo riporta "indietro" alla struttura della versione 2
        Room.databaseBuilder(ctx, StafirDatabase::class.java, name).allowMainThreadQueries().build().apply {
            runBlocking { mediaDao().insertAll(listOf(media(1), media(2))) }
            val w: SupportSQLiteDatabase = openHelper.writableDatabase
            w.execSQL("DROP TABLE face"); w.execSQL("DROP TABLE person"); w.execSQL("DROP TABLE album"); w.execSQL("DROP TABLE album_item")
            // toglie la colonna facesVersion ricreando la tabella (DROP COLUMN non c'è nelle versioni di SQLite più vecchie)
            fun strings(sql: String) = w.query(sql).use { c -> buildList { while (c.moveToNext()) add(c.getString(0)) } }
            val create = strings("SELECT sql FROM sqlite_master WHERE type='table' AND name='media'").single()
                .replace(Regex(",\\s*`facesVersion`[^,)]*"), "")
                .replace(Regex(",\\s*`ocrVersion`[^,)]*"), "")
            val indices = strings("SELECT sql FROM sqlite_master WHERE type='index' AND tbl_name='media' AND sql IS NOT NULL")
            val cols = w.query("PRAGMA table_info(media)").use { c -> buildList { while (c.moveToNext()) add(c.getString(1)) } }
                .filter { it != "facesVersion" && it != "ocrVersion" }.joinToString(", ") { "`$it`" }
            assertTrue("facesVersion" !in create && "ocrVersion" !in create)
            w.execSQL("ALTER TABLE media RENAME TO media_old")
            w.execSQL(create)
            w.execSQL("INSERT INTO media ($cols) SELECT $cols FROM media_old")
            w.execSQL("DROP TABLE media_old")
            indices.forEach { w.execSQL(it) }
            w.execSQL("PRAGMA user_version = 2")
            close()
        }
        // 2) riapre con la migrazione: Room verifica che la struttura risultante sia identica a quella attesa
        val db = Room.databaseBuilder(ctx, StafirDatabase::class.java, name).addMigrations(MIGRATION_2_3, MIGRATION_3_4, MIGRATION_4_5).allowMainThreadQueries().build()
        runBlocking {
            assertEquals(2, db.mediaDao().count())
            assertEquals(0, db.mediaDao().byId(1)!!.facesVersion)
            assertEquals(0, db.mediaDao().byId(1)!!.ocrVersion)
            assertTrue(db.faceDao().allPersons().isEmpty())
            assertTrue(db.albumDao().names().isEmpty())
        }
        db.close()
        ctx.deleteDatabase(name)
    }

    /** Album: si creano, si riempiono (senza doppioni), si cercano, si svuotano; i file spariti escono da soli. */
    @Test fun albums() = runBlocking {
        val db = Room.inMemoryDatabaseBuilder(ctx, StafirDatabase::class.java).allowMainThreadQueries().build()
        val md = db.mediaDao(); val ad = db.albumDao()
        md.insertAll((1L..5L).map { media(it) })
        val (id, created) = ad.getOrCreate("Canada")
        assertTrue(created)
        assertEquals(id to false, ad.getOrCreate("canada"))
        assertEquals(3, ad.add(id, listOf(1L, 2L, 3L)))
        assertEquals(1, ad.add(id, listOf(2L, 3L, 4L)))
        assertEquals(4, ad.count(id))
        assertEquals(4, md.countRaw(SearchSqlBuilder.count(SearchQuery(albumId = id), .6f)))
        // l'album si combina con la ricerca
        assertEquals(1, md.countRaw(SearchSqlBuilder.count(SearchQuery(albumId = id, dateRange = com.stafir.domain.DateRange(4000, 5000, "x")), .6f)))
        val list = ad.albums().first()
        assertEquals(listOf("Canada"), list.map { it.name })
        assertEquals(4, list.single().count)
        assertEquals(4L, list.single().coverId) // il più recente
        ad.remove(id, listOf(4L))
        assertEquals(3L, ad.albums().first().single().coverId)
        // un file cancellato dal telefono sparisce dall'album
        md.deleteCompletely(listOf(3L))
        assertEquals(2, ad.count(id))
        ad.removeMissing()
        ad.rename(id, "Canada 2024")
        assertEquals("Canada 2024", ad.album(id).first()!!.name)
        ad.delete(id)
        assertTrue(ad.albums().first().isEmpty())
        assertEquals(4, md.count()) // i file restano
        db.close()
    }
}
