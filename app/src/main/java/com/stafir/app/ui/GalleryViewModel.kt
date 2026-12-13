package com.stafir.app.ui

import com.stafir.domain.L

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import androidx.paging.Pager
import androidx.paging.PagingConfig
import androidx.paging.PagingData
import androidx.paging.cachedIn
import androidx.work.WorkInfo
import com.stafir.app.StafirApp
import com.stafir.app.indexing.AnalysisWorker
import com.stafir.app.system.DeviceHelper
import com.stafir.app.system.Permissions
import com.stafir.app.indexing.AnalysisPipeline
import com.stafir.core.db.AlbumEntity
import com.stafir.core.db.AlbumWithCover
import com.stafir.core.db.FaceWithPerson
import com.stafir.core.db.IdKind
import com.stafir.core.db.KindStat
import com.stafir.core.db.PersonName
import com.stafir.core.db.PersonWithCover
import com.stafir.core.db.MediaEntity
import com.stafir.core.db.MonthCount
import com.stafir.core.db.StateStat
import com.stafir.core.search.SearchSqlBuilder
import com.stafir.app.ui.common.Format
import com.stafir.domain.Action
import com.stafir.domain.ActionCommand
import com.stafir.domain.CommandParser
import com.stafir.domain.Concept
import com.stafir.domain.DateRange
import com.stafir.domain.ItalianQueryParser
import com.stafir.domain.MediaTypeFilter
import com.stafir.domain.PersonFilter
import com.stafir.domain.PlaceFilter
import com.stafir.domain.PlaceLevel
import com.stafir.domain.SearchQuery
import com.stafir.domain.Source
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.sample
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.LocalDate
import java.time.ZoneId

/** Stato dell'analisi mostrato nella schermata principale. */
data class AnalysisUi(
    val total: Int = 0,
    val analyzed: Int = 0,
    val failed: Int = 0,
    val pending: Int = 0,
    val running: Boolean = false,
    val waitingForCharge: Boolean = false,
    val tooHot: Boolean = false,
    val etaSeconds: Long = -1,
    /** File già analizzati in cui cercare ancora i volti. */
    val facesPending: Int = 0,
)

/** Cosa mostrare sotto la barra: risultati, frase capita, avvisi. */
data class SearchUi(
    val understood: List<String> = emptyList(),
    val notice: String? = null,
    val resultCount: Int = -1,
    /** Comando da confermare (es. «Crea l'album «Canada»» su 42 file). */
    val command: PendingCommand? = null,
)

/** Un comando capito dalla frase, in attesa del tocco su «Esegui». */
data class PendingCommand(
    val command: ActionCommand,
    val query: SearchQuery,
    val count: Int,
    /** Perché non si può eseguire (null = si può). */
    val problem: String? = null,
) {
    val runnable: Boolean get() = problem == null
}

/** Cosa deve fare l'interfaccia dopo un comando. */
sealed interface CommandEffect {
    data class Message(val text: String) : CommandEffect
    data class OpenAlbum(val albumId: Long, val text: String) : CommandEffect
    data class Share(val uris: List<android.net.Uri>) : CommandEffect
    /** Conferma di sistema (cestino, preferiti, permesso di spostare i file). */
    data class Confirm(val sender: android.content.IntentSender) : CommandEffect
}

data class FilterOptions(
    val years: List<String> = emptyList(),
    val places: List<PlaceFilter> = emptyList(),
    val people: List<PersonFilter> = emptyList(),
)

@OptIn(ExperimentalCoroutinesApi::class, FlowPreview::class)
class GalleryViewModel(app: Application) : AndroidViewModel(app) {

    private val stafir = app as StafirApp
    private val container = stafir.container
    private val dao get() = container.database.mediaDao()
    val settings = container.settings

    val text = MutableStateFlow("")
    /** Filtri toccati sotto la barra. */
    val chips = MutableStateFlow(SearchQuery())

    private val _search = MutableStateFlow(SearchUi())
    val search: StateFlow<SearchUi> = _search.asStateFlow()

    private val _options = MutableStateFlow(FilterOptions())
    val options: StateFlow<FilterOptions> = _options.asStateFlow()

    private var parser: ItalianQueryParser = ItalianQueryParser()
    private var parserBuiltAt = 0L
    private var parserTick = -1L
    private var parserAnalyzed = -1

    /**
     * Il parser conosce i luoghi dell'archivio: lo ricostruiamo quando cambiano i file o quando
     * l'analisi ha trovato nuovi luoghi, e comunque non più di una volta ogni pochi secondi.
     */
    private suspend fun currentParser(): ItalianQueryParser {
        val now = System.currentTimeMillis()
        val tick = stafir.syncTick.value
        val analyzed = dao.stateStats().firstOrNull { it.analysisState == 1 }?.count ?: 0
        val changed = tick != parserTick || analyzed != parserAnalyzed
        if ((changed && now - parserBuiltAt > 3_000) || now - parserBuiltAt > 60_000 || parserTick == -1L) {
            parser = container.buildParser()
            parserBuiltAt = now
            parserTick = tick
            parserAnalyzed = analyzed
        }
        return parser
    }

    /** Ultima ricerca per cui la griglia è stata riportata in cima (per non perdere la posizione). */
    var lastScrolledQuery: SearchQuery? = null
    /** Posizione dell'ultima foto vista nel visualizzatore, per ritrovarla nella griglia. */
    var lastViewedIndex: Int? = null

    private val effectiveQuery: Flow<SearchQuery> =
        combine(text.debounce(250), chips, stafir.syncTick) { t, c, _ -> t to c }
            .mapLatest { (t, c) -> resolve(t, c) }
            .flowOn(Dispatchers.IO)
            .distinctUntilChanged()

    val currentQuery: StateFlow<SearchQuery> =
        effectiveQuery.stateIn(viewModelScope, SharingStarted.Eagerly, SearchQuery())

    val paging: Flow<PagingData<MediaEntity>> = currentQuery
        .flatMapLatest { q ->
            val minConf = settings.current.minConfidence
            Pager(
                PagingConfig(pageSize = 150, initialLoadSize = 300, prefetchDistance = 150, enablePlaceholders = true, maxSize = 3000),
            ) { dao.pagingSource(SearchSqlBuilder.select(q, minConf)) }.flow
        }
        .cachedIn(viewModelScope)

    /** Quanti file per mese tra i risultati attuali: le intestazioni della griglia. */
    @OptIn(ExperimentalCoroutinesApi::class)
    val sections: StateFlow<List<MonthCount>> = combine(currentQuery, dao.uiVersion()) { q, _ -> q }
        .mapLatest { q -> dao.monthsRaw(SearchSqlBuilder.months(q, settings.current.minConfidence)) }
        .flowOn(Dispatchers.IO)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    private suspend fun resolve(t: String, c: SearchQuery): SearchQuery {
        CommandParser.parse(t)?.let { return resolveCommand(it, c) }
        val parsed = currentParser().parse(t)
        var q = parsed.mergedWith(c)
        val notices = mutableListOf<String>()
        parsed.command?.let {
            notices += if (it.verb in RUNNABLE_VERBS) {
                L("Non ho capito bene il comando. Prova così: «crea un album Mare con le foto del mare», «metti le foto di Marco nell'album Famiglia», ") +
                    L("«sposta gli screenshot nella cartella Archivio», «elimina gli screenshot del 2021», «condividi le foto di agosto», ") +
                    L("«aggiungi ai preferiti i selfie». Intanto ti mostro i file.")
            } else {
                L("Ho capito il comando «%s» (%s): arriverà in una prossima fase. ", it.verb, it.description) +
                    L("Intanto ti mostro i file a cui si applicherebbe.")
            }
        }
        val minConf = settings.current.minConfidence
        var count = dao.countRaw(SearchSqlBuilder.count(q, minConf))
        if (count == 0 && q.freeText.isNotEmpty()) {
            val words = q.freeText.joinToString(", ") { "«$it»" }
            q = q.copy(freeText = emptyList())
            count = dao.countRaw(SearchSqlBuilder.count(q, minConf))
            notices += L("Non ho trovato %s. Se è il nome di una persona, apri «Persone» e dai un nome al suo volto. ", words) +
                L("Ecco i risultati senza %s.", if (parsed.freeText.size > 1) L("queste parole") else L("questa parola"))
        }
        _search.value = SearchUi(
            understood = parsed.explain(),
            notice = notices.joinToString("\n").ifEmpty { null },
            resultCount = count,
        )
        return q
    }

    /**
     * Frase con un comando: i file a cui si applica sono quelli descritti dopo il verbo.
     * Per sicurezza qui le parole non capite NON vengono ignorate (meglio nessun file che quelli sbagliati).
     */
    private suspend fun resolveCommand(cmd: ActionCommand, c: SearchQuery): SearchQuery {
        val parsed = currentParser().parse(cmd.query)
        val noFiles = cmd.query.isBlank() && c.isEmpty
        // senza descrizione dei file non si mostra nulla (un album nuovo può nascere vuoto)
        val q = if (noFiles) SearchQuery(albumId = NO_ALBUM) else parsed.mergedWith(c)
        val count = if (noFiles) 0 else dao.countRaw(SearchSqlBuilder.count(q, settings.current.minConfidence))
        val needsName = cmd.action == Action.CREATE_ALBUM || cmd.action == Action.ADD_TO_ALBUM || cmd.action == Action.MOVE_TO_FOLDER
        val limit = when (cmd.action) {
            Action.SHARE -> MAX_SHARE
            Action.TRASH, Action.FAVORITE, Action.UNFAVORITE, Action.MOVE_TO_FOLDER -> MAX_SYSTEM
            else -> Int.MAX_VALUE
        }
        val problem = when {
            needsName && cmd.target == null ->
                if (cmd.action == Action.MOVE_TO_FOLDER) L("Manca il nome della cartella: es. «sposta gli screenshot nella cartella Archivio».")
                else L("Manca il nome dell'album: es. «crea un album Canada con le foto in Canada».")
            noFiles && cmd.action != Action.CREATE_ALBUM -> L("Dimmi a quali file: es. «%s».", example(cmd.action))
            !noFiles && count == 0 -> L("Nessun file corrisponde: controlla la frase.")
            count > limit -> L("Sono %s file: per sicurezza al massimo %s alla volta. Restringi la ricerca (es. aggiungi l'anno).", Format.count(count), Format.count(limit))
            else -> null
        }
        val pending = PendingCommand(cmd, q, count, problem)
        val words = parsed.freeText.takeIf { it.isNotEmpty() }?.joinToString(", ") { "«$it»" }
        _search.value = SearchUi(
            understood = listOf("⚙️ ${cmd.title}") + parsed.explain(),
            notice = words?.let { L("Cerco %s nel nome dei file e nel testo delle foto.", it) },
            resultCount = count,
            command = pending,
        )
        return q
    }

    private fun example(a: Action) = when (a) {
        Action.TRASH -> L("elimina gli screenshot del 2021")
        Action.SHARE -> L("condividi le foto del mare di agosto")
        Action.FAVORITE -> L("aggiungi ai preferiti i selfie in Colombia")
        Action.UNFAVORITE -> L("togli dai preferiti gli screenshot")
        Action.MOVE_TO_FOLDER -> L("sposta gli screenshot nella cartella Archivio")
        else -> L("metti le foto del mare nell'album Estate")
    }

    // ---------- Esecuzione dei comandi ----------

    private val albumDao get() = container.database.albumDao()

    private val _effects = kotlinx.coroutines.flow.MutableSharedFlow<CommandEffect>(extraBufferCapacity = 8)
    val effects: kotlinx.coroutines.flow.SharedFlow<CommandEffect> = _effects

    /** Operazione lunga in corso (es. «Sposto 120 file…»), null se nessuna. */
    private val _busy = MutableStateFlow<String?>(null)
    val busy: StateFlow<String?> = _busy.asStateFlow()

    /** Comando che aspetta la conferma di sistema. */
    private var awaiting: Pair<PendingCommand, List<IdKind>>? = null

    fun runCommand() {
        val pc = _search.value.command?.takeIf { it.runnable } ?: return
        if (_busy.value != null) return
        viewModelScope.launch(Dispatchers.IO) {
            val rows = if (pc.count == 0) emptyList() else dao.idsRaw(SearchSqlBuilder.ids(pc.query, settings.current.minConfidence))
            val uris = rows.map { com.stafir.core.media.MediaStoreSync.contentUri(it.id, it.isVideo) }
            val resolver = getApplication<Application>().contentResolver
            val target = pc.command.target ?: ""
            when (pc.command.action) {
                Action.CREATE_ALBUM, Action.ADD_TO_ALBUM -> {
                    val (id, created) = albumDao.getOrCreate(target)
                    val added = albumDao.add(id, rows.map { it.id })
                    val text = when {
                        created && added == 0 -> L("Creato l'album «%s» (vuoto): aggiungi i file selezionandoli nella griglia", target)
                        created -> L("Creato l'album «%s» con %s", target, Format.plural(added, "file", "file"))
                        added == rows.size -> L("Aggiunti %s all'album «%s»", Format.plural(added, "file", "file"), target)
                        else -> L("Album «%s»: %s (gli altri c'erano già)", target, Format.plural(added, L("file nuovo"), L("file nuovi")))
                    }
                    withContext(Dispatchers.Main) { text.let { clearAll(); _effects.tryEmit(CommandEffect.OpenAlbum(id, it)) } }
                }
                Action.SHARE -> _effects.tryEmit(CommandEffect.Share(uris))
                Action.TRASH -> confirm(pc, rows, android.provider.MediaStore.createTrashRequest(resolver, uris, true))
                Action.FAVORITE -> confirm(pc, rows, android.provider.MediaStore.createFavoriteRequest(resolver, uris, true))
                Action.UNFAVORITE -> confirm(pc, rows, android.provider.MediaStore.createFavoriteRequest(resolver, uris, false))
                Action.MOVE_TO_FOLDER -> confirm(pc, rows, android.provider.MediaStore.createWriteRequest(resolver, uris))
            }
        }
    }

    private fun confirm(pc: PendingCommand, rows: List<IdKind>, pi: android.app.PendingIntent) {
        awaiting = pc to rows
        _effects.tryEmit(CommandEffect.Confirm(pi.intentSender))
    }

    /** Risposta alla conferma di sistema. */
    fun commandConfirmed(ok: Boolean) {
        val (pc, rows) = awaiting ?: return
        awaiting = null
        if (!ok) { _effects.tryEmit(CommandEffect.Message(L("Annullato: nessun file è stato toccato"))); return }
        val n = Format.plural(rows.size, "file", "file")
        when (pc.command.action) {
            Action.TRASH -> done(L("Spostati nel cestino %s (si possono recuperare dal cestino della Galleria per 30 giorni)", n))
            Action.FAVORITE -> done(L("Aggiunti ai preferiti %s", n))
            Action.UNFAVORITE -> done(L("Tolti dai preferiti %s", n))
            Action.MOVE_TO_FOLDER -> moveFiles(pc.command.target ?: L("Stafir"), rows)
            else -> Unit
        }
    }

    private fun done(text: String) {
        clearAll()
        refresh()
        _effects.tryEmit(CommandEffect.Message(text))
    }

    /** Sposta i file nella cartella Immagini/<nome> (la Galleria la mostra come album). */
    private fun moveFiles(name: String, rows: List<IdKind>) = viewModelScope.launch(Dispatchers.IO) {
        val folder = name.replace(Regex("""[\\/:*?"<>|]"""), " ").replace(Regex("""\s+"""), " ").trim().ifEmpty { L("Stafir") }
        val path = "Pictures/$folder/"
        val resolver = getApplication<Application>().contentResolver
        val moved = mutableListOf<Long>()
        var failed = 0
        rows.forEachIndexed { i, r ->
            if (i % 10 == 0) _busy.value = L("Sposto i file nella cartella «%s»… %s di %s", folder, i + 1, rows.size)
            val values = android.content.ContentValues().apply { put(android.provider.MediaStore.MediaColumns.RELATIVE_PATH, path) }
            val ok = runCatching {
                resolver.update(com.stafir.core.media.MediaStoreSync.contentUri(r.id, r.isVideo), values, null, null) > 0
            }.getOrDefault(false)
            if (ok) moved += r.id else failed++
        }
        moved.chunked(500).forEach { dao.setFolder(it, path, folder) }
        _busy.value = null
        dao.bumpUi()
        withContext(Dispatchers.Main) {
            done(
                L("Spostati %s nella cartella Immagini/%s", Format.plural(moved.size, "file", "file"), folder) +
                    if (failed > 0) L(" (%s non spostati: forse già presenti con lo stesso nome)", failed) else "",
            )
        }
    }

    // ---------- Album ----------

    val albums: StateFlow<List<AlbumWithCover>> = albumDao.albums()
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    fun album(id: Long): Flow<AlbumEntity?> = albumDao.album(id)

    private val albumPagers = HashMap<Long, Flow<PagingData<MediaEntity>>>()

    /** Foto e video di un album (la stessa lista per la griglia e il visualizzatore). */
    fun albumPaging(id: Long): Flow<PagingData<MediaEntity>> = albumPagers.getOrPut(id) {
        Pager(PagingConfig(pageSize = 120, initialLoadSize = 240, enablePlaceholders = true, maxSize = 3000)) {
            dao.pagingSource(SearchSqlBuilder.select(SearchQuery(albumId = id), settings.current.minConfidence))
        }.flow.cachedIn(viewModelScope)
    }

    suspend fun albumNames(): List<String> = withContext(Dispatchers.IO) { albumDao.names() }

    /** Crea l'album (o usa quello con lo stesso nome) e ci mette i file selezionati. */
    fun addSelectionToAlbum(name: String, onDone: (String) -> Unit) =
        addToAlbum(name, _selection.value.toList()) { clearSelection(); onDone(it) }

    fun addToAlbum(name: String, ids: List<Long>, onDone: (String) -> Unit) = viewModelScope.launch(Dispatchers.IO) {
        val (id, created) = albumDao.getOrCreate(name.trim())
        val added = albumDao.add(id, ids)
        dao.bumpUi()
        val text = (if (created) L("Creato l'album «%s»: ", name.trim()) else L("Album «%s»: ", name.trim())) +
            Format.plural(added, L("file aggiunto"), L("file aggiunti"))
        withContext(Dispatchers.Main) { onDone(text) }
    }

    fun createAlbum(name: String, onDone: (Long) -> Unit) = viewModelScope.launch(Dispatchers.IO) {
        val (id, _) = albumDao.getOrCreate(name.trim())
        withContext(Dispatchers.Main) { onDone(id) }
    }

    fun removeFromAlbum(albumId: Long, ids: Collection<Long>) = viewModelScope.launch(Dispatchers.IO) {
        albumDao.remove(albumId, ids); dao.bumpUi()
    }

    fun renameAlbum(albumId: Long, name: String) = viewModelScope.launch(Dispatchers.IO) { albumDao.rename(albumId, name.trim()) }

    fun deleteAlbum(albumId: Long) = viewModelScope.launch(Dispatchers.IO) { albumDao.delete(albumId) }

    // ---------- Filtri toccabili ----------

    fun toggleType(type: MediaTypeFilter) = chips.value.let {
        chips.value = it.copy(mediaType = if (it.mediaType == type) MediaTypeFilter.ANY else type)
    }

    fun toggleFavorites() = chips.value.let { chips.value = it.copy(favoritesOnly = !it.favoritesOnly) }

    fun toggleSource(s: Source) = chips.value.let {
        chips.value = it.copy(sources = if (s in it.sources) it.sources - s else it.sources + s)
    }

    fun toggleConcept(c: Concept) = chips.value.let {
        chips.value = it.copy(concepts = if (it.concepts.any { x -> x.id == c.id }) it.concepts.filterNot { x -> x.id == c.id } else it.concepts + c)
    }

    fun togglePlace(p: PlaceFilter) = chips.value.let {
        chips.value = it.copy(places = if (p in it.places) it.places - p else it.places + p)
    }

    fun togglePerson(p: PersonFilter) = chips.value.let {
        chips.value = it.copy(people = if (it.people.any { x -> x.id == p.id }) it.people.filterNot { x -> x.id == p.id } else it.people + p)
    }

    // ---------- Persone (volti) ----------

    private val faceDao get() = container.database.faceDao()
    private val faceIndex get() = container.faceIndex

    /** Persone da mostrare (almeno 2 volti, o con un nome), aggiornate al massimo ogni 1,5 secondi durante l'analisi. */
    @OptIn(FlowPreview::class)
    val people: StateFlow<List<PersonWithCover>> = faceDao.people(minFaces = 2).sample(1500)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    fun person(id: Long): Flow<PersonWithCover?> = faceDao.personWithCover(id)

    private val personPagers = HashMap<Long, Flow<PagingData<MediaEntity>>>()

    /** Foto e video di una persona (la stessa lista per la griglia e il visualizzatore, così gli indici coincidono). */
    fun personPaging(id: Long): Flow<PagingData<MediaEntity>> = personPagers.getOrPut(id) {
        Pager(PagingConfig(pageSize = 120, initialLoadSize = 240, enablePlaceholders = true, maxSize = 3000)) {
            dao.pagingSource(SearchSqlBuilder.select(SearchQuery(people = listOf(PersonFilter(id, ""))), settings.current.minConfidence))
        }.flow.cachedIn(viewModelScope)
    }

    suspend fun facesOf(mediaId: Long): List<FaceWithPerson> = withContext(Dispatchers.IO) { faceDao.facesWithPerson(mediaId) }
    suspend fun namedPeople(): List<PersonName> = withContext(Dispatchers.IO) { faceDao.namedPeople() }

    /** Dopo ogni modifica alle persone: griglie, filtri e comprensione delle frasi si aggiornano. */
    private suspend fun afterPeopleChange() {
        dao.bumpUi()
        parserBuiltAt = 0
        loadFilterOptions()
    }

    fun renamePerson(id: Long, name: String, onDone: (Long) -> Unit = {}) = viewModelScope.launch(Dispatchers.IO) {
        val finalId = faceIndex.rename(id, name); afterPeopleChange(); withContext(Dispatchers.Main) { onDone(finalId) }
    }
    fun mergePeople(keep: Long, drop: Long) = viewModelScope.launch(Dispatchers.IO) { faceIndex.merge(keep, drop); afterPeopleChange() }
    fun removeFace(faceId: Long) = viewModelScope.launch(Dispatchers.IO) { faceIndex.removeFace(faceId); afterPeopleChange() }
    fun removePersonFromMedia(personId: Long, mediaId: Long) = viewModelScope.launch(Dispatchers.IO) { faceIndex.removePersonFromMedia(personId, mediaId); afterPeopleChange() }
    fun assignFace(faceId: Long, personId: Long) = viewModelScope.launch(Dispatchers.IO) { faceIndex.assignFace(faceId, personId); afterPeopleChange() }
    fun nameFace(faceId: Long, name: String, onDone: (Long?) -> Unit = {}) = viewModelScope.launch(Dispatchers.IO) {
        val id = faceIndex.nameFace(faceId, name); afterPeopleChange(); withContext(Dispatchers.Main) { onDone(id) }
    }
    fun hidePerson(id: Long) = viewModelScope.launch(Dispatchers.IO) { faceIndex.hide(id); afterPeopleChange() }

    fun setYear(year: String?) {
        val zone = ZoneId.systemDefault()
        val range = year?.toIntOrNull()?.let {
            DateRange(
                LocalDate.of(it, 1, 1).atStartOfDay(zone).toInstant().toEpochMilli(),
                LocalDate.of(it + 1, 1, 1).atStartOfDay(zone).toInstant().toEpochMilli(),
                year,
            )
        }
        chips.value = chips.value.copy(dateRange = range)
    }

    fun clearAll() {
        text.value = ""
        chips.value = SearchQuery()
    }

    fun loadFilterOptions() {
        viewModelScope.launch(Dispatchers.IO) {
            val years = dao.years().map { it.value }.filter { it.length == 4 }
            val places = dao.countries().take(10).map { PlaceFilter(PlaceLevel.COUNTRY, it.value) } +
                dao.regions().take(15).map { PlaceFilter(PlaceLevel.REGION, it.value) } +
                dao.cities().take(30).map { PlaceFilter(PlaceLevel.CITY, it.value) }
            val people = container.database.faceDao().namedPeople().map { PersonFilter(it.id, it.name) }
            _options.value = FilterOptions(years, places, people)
        }
    }

    // ---------- Selezione multipla ----------

    private val _selection = MutableStateFlow<Set<Long>>(emptySet())
    val selection: StateFlow<Set<Long>> = _selection.asStateFlow()
    /** Serve per sapere se un id selezionato è un video (per costruire l'URI). */
    private val selectedKinds = java.util.concurrent.ConcurrentHashMap<Long, Boolean>()
    /** Mesi selezionati per intero dall'intestazione (per mostrare il segno di spunta). */
    private val _fullMonths = MutableStateFlow<Set<String>>(emptySet())
    val fullMonths: StateFlow<Set<String>> = _fullMonths.asStateFlow()

    fun toggleSelection(m: MediaEntity) {
        val s = _selection.value
        if (m.id in s) {
            _selection.value = s - m.id
            _fullMonths.value = _fullMonths.value - monthKey(m.dateTaken)
        } else {
            _selection.value = s + m.id
        }
        selectedKinds[m.id] = m.isVideo
    }

    fun clearSelection() {
        _selection.value = emptySet()
        _fullMonths.value = emptySet()
        selectedKinds.clear()
    }

    /** Seleziona tutti i risultati attuali (anche quelli non ancora caricati nella griglia). */
    fun selectAll() = viewModelScope.launch(Dispatchers.IO) {
        val rows = dao.idsRaw(SearchSqlBuilder.ids(currentQuery.value, settings.current.minConfidence))
        rows.forEach { selectedKinds[it.id] = it.isVideo }
        _selection.value = _selection.value + rows.mapTo(HashSet(rows.size)) { it.id }
        _fullMonths.value = sections.value.mapTo(HashSet()) { it.month }
    }

    /** Seleziona (o deseleziona) tutti i file di un mese, dall'intestazione della griglia. */
    fun toggleMonth(month: String) = viewModelScope.launch(Dispatchers.IO) {
        val rows = dao.idsRaw(SearchSqlBuilder.ids(currentQuery.value, settings.current.minConfidence, month))
        val ids = rows.mapTo(HashSet(rows.size)) { it.id }
        if (month in _fullMonths.value) {
            _selection.value = _selection.value - ids
            _fullMonths.value = _fullMonths.value - month
        } else {
            rows.forEach { selectedKinds[it.id] = it.isVideo }
            _selection.value = _selection.value + ids
            _fullMonths.value = _fullMonths.value + month
        }
    }

    private fun monthKey(ms: Long): String =
        java.time.YearMonth.from(java.time.Instant.ofEpochMilli(ms).atZone(ZoneId.systemDefault())).toString()

    fun selectedUris() = _selection.value.map {
        com.stafir.core.media.MediaStoreSync.contentUri(it, selectedKinds[it] ?: false)
    }

    // ---------- Stato analisi ----------

    /** Statistiche lette ogni pochi secondi (non a ogni scrittura, per non rallentare l'analisi). */
    private fun <T> polled(periodMs: Long, read: suspend () -> T): Flow<T> = flow {
        while (true) {
            emit(read())
            delay(periodMs)
        }
    }.flowOn(Dispatchers.IO)

    val kindStats: StateFlow<List<KindStat>> = stafir.syncTick
        .mapLatest { withContext(Dispatchers.IO) { dao.kindStats() } }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())
    private val stateStats: Flow<Triple<List<StateStat>, Int, Int>> = polled(2_000) {
        val s = settings.current
        Triple(
            dao.stateStats(),
            if (s.recognizeFaces) dao.facesPendingCount(AnalysisPipeline.FACES_VERSION, s.recognizeVideos) else 0,
            if (s.recognizeText) dao.ocrPendingCount(AnalysisPipeline.OCR_VERSION, AnalysisPipeline.textLabels) else 0,
        )
    }
    private val workInfo: Flow<WorkInfo?> = container.scheduler.analysisInfo

    val analysis: StateFlow<AnalysisUi> = combine(stateStats, workInfo, settings.values) { (stats, facesPending, textPending), info, s ->
        val analyzed = stats.firstOrNull { it.analysisState == 1 }?.count ?: 0
        val failed = stats.firstOrNull { it.analysisState == -1 }?.count ?: 0
        val pending = (stats.firstOrNull { it.analysisState == 0 }?.count ?: 0) + maxOf(facesPending, textPending)
        val running = info?.state == WorkInfo.State.RUNNING
        val enqueued = info?.state == WorkInfo.State.ENQUEUED || info?.state == WorkInfo.State.BLOCKED
        val progress = info?.progress
        val rate = settings.analysisRate
        val eta = progress?.getLong(AnalysisWorker.KEY_ETA, -1L)?.takeIf { it >= 0 }
            ?: if (rate > 0) (pending / rate).toLong() else -1L
        AnalysisUi(
            total = analyzed + failed + pending,
            analyzed = analyzed,
            failed = failed,
            pending = pending,
            running = running,
            waitingForCharge = enqueued && s.onlyWhileCharging && pending > 0,
            tooHot = progress?.getString(AnalysisWorker.KEY_STATE) == AnalysisWorker.PAUSED_HOT,
            etaSeconds = eta,
            facesPending = facesPending,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), AnalysisUi())

    fun analyzeNow() = container.scheduler.scheduleAnalysis(now = true)
    fun stopAnalysis() = container.scheduler.stopAnalysis()

    /** L'analisi sembrava in corso ma si è fermata senza finire: probabilmente l'ha chiusa il sistema. */
    val killedBySystem: StateFlow<Boolean> = workInfo.map { info ->
        settings.analysisRunning &&
            info?.state != WorkInfo.State.RUNNING &&
            System.currentTimeMillis() - settings.analysisHeartbeat > 3 * 60_000
    }.stateIn(viewModelScope, SharingStarted.Eagerly, false)

    fun dismissKilledBanner() {
        settings.analysisRunning = false
    }

    val partialAccess: Boolean
        get() = Permissions.hasMediaAccess(getApplication()) && !Permissions.hasFullMediaAccess(getApplication())

    val needsBatterySetup: Boolean
        get() = DeviceHelper.isXiaomi &&
            (!DeviceHelper.isIgnoringBatteryOptimizations(getApplication()) || !settings.current.autostartConfirmed)

    fun refresh() = stafir.requestSync(0)

    companion object {
        /** Album inesistente: una ricerca che non trova nulla. */
        const val NO_ALBUM = -1L
        /** Verbi che Stafir sa già eseguire (se la frase è completa). */
        val RUNNABLE_VERBS = setOf("sposta", "aggiungi", "elimina", "condividi")
        const val MAX_SHARE = 500
        /** Massimo di file per una conferma di sistema (cestino, preferiti, spostamento). */
        const val MAX_SYSTEM = 2_000
    }

    suspend fun mediaById(id: Long): MediaEntity? = withContext(Dispatchers.IO) { dao.byId(id) }

    suspend fun labelsFor(id: Long) = withContext(Dispatchers.IO) { dao.labelsFor(id) }

    init {
        loadFilterOptions()
        stafir.syncTick.onEach { loadFilterOptions() }.launchIn(viewModelScope)
    }
}
