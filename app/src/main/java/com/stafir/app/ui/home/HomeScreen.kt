package com.stafir.app.ui.home

import com.stafir.domain.name

import com.stafir.domain.L

import android.app.Activity
import android.content.Intent
import android.provider.MediaStore
import android.speech.RecognizerIntent
import android.widget.Toast
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.material.icons.filled.Deselect
import androidx.compose.material.icons.filled.SelectAll
import androidx.compose.material.icons.filled.VerticalAlignBottom
import androidx.compose.material.icons.filled.VerticalAlignTop
import androidx.compose.material3.SmallFloatingActionButton
import androidx.compose.runtime.derivedStateOf
import com.stafir.domain.SectionLayout
import kotlinx.coroutines.delay
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Mic
import androidx.compose.material.icons.filled.People
import androidx.compose.material.icons.filled.LibraryAdd
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material3.AssistChip
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.foundation.layout.offset
import androidx.compose.ui.unit.IntOffset
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.paging.compose.LazyPagingItems
import androidx.paging.compose.collectAsLazyPagingItems
import androidx.paging.compose.itemKey
import coil3.compose.AsyncImage
import com.stafir.app.ui.AnalysisUi
import com.stafir.app.ui.CommandEffect
import com.stafir.app.ui.GalleryViewModel
import com.stafir.app.ui.PendingCommand
import com.stafir.app.ui.albums.AddToAlbumDialog
import com.stafir.domain.Action
import com.stafir.app.ui.common.Format
import com.stafir.app.ui.common.Thumb
import com.stafir.core.db.MediaEntity
import com.stafir.domain.MediaTypeFilter
import com.stafir.domain.PlaceLevel
import com.stafir.domain.Source
import com.stafir.domain.Vocabulary
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import androidx.compose.runtime.snapshotFlow
import kotlin.math.roundToInt

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(
    vm: GalleryViewModel,
    onOpen: (Int) -> Unit,
    onSettings: () -> Unit,
    onStats: () -> Unit,
    onBatteryGuide: () -> Unit,
    onPeople: () -> Unit,
    onAlbums: () -> Unit = {},
    onAlbum: (Long) -> Unit = {},
) {
    val ctx = LocalContext.current
    val items = vm.paging.collectAsLazyPagingItems()
    val text by vm.text.collectAsStateWithLifecycle()
    val chips by vm.chips.collectAsStateWithLifecycle()
    val search by vm.search.collectAsStateWithLifecycle()
    val analysis by vm.analysis.collectAsStateWithLifecycle()
    val selection by vm.selection.collectAsStateWithLifecycle()
    val settings by vm.settings.values.collectAsStateWithLifecycle()
    val killed by vm.killedBySystem.collectAsStateWithLifecycle()
    val sections by vm.sections.collectAsStateWithLifecycle()
    val fullMonths by vm.fullMonths.collectAsStateWithLifecycle()
    // Intestazioni per mese solo quando i conteggi corrispondono alla griglia (durante un aggiornamento: griglia semplice)
    val layout = remember(sections, items.itemCount) {
        if (sections.isNotEmpty() && sections.sumOf { it.count } == items.itemCount) SectionLayout(sections.map { it.count })
        else SectionLayout.flat(items.itemCount)
    }
    val gridState = rememberLazyGridState()
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    // Scorrendo i risultati la tastiera si chiude da sola
    LaunchedEffect(gridState.isScrollInProgress) {
        if (gridState.isScrollInProgress) focus.clearFocus()
    }

    val selecting = selection.isNotEmpty()
    var searchFocused by remember { mutableStateOf(false) }
    // "Indietro": prima chiude la tastiera, poi annulla la selezione, poi azzera la ricerca.
    BackHandler(enabled = searchFocused) { focus.clearFocus() }
    BackHandler(enabled = !searchFocused && selecting) { vm.clearSelection() }
    BackHandler(enabled = !searchFocused && !selecting && (text.isNotEmpty() || !chips.isEmpty)) { vm.clearAll() }

    // Torna in cima solo quando cambia davvero la ricerca (non al ritorno dal visualizzatore)
    val query by vm.currentQuery.collectAsStateWithLifecycle()
    LaunchedEffect(query) {
        if (vm.lastScrolledQuery != null && vm.lastScrolledQuery != query) gridState.scrollToItem(0)
        vm.lastScrolledQuery = query
    }
    // Al ritorno dal visualizzatore, mostra la foto vista per ultima se è fuori schermo
    LaunchedEffect(Unit) {
        val idx = vm.lastViewedIndex ?: return@LaunchedEffect
        vm.lastViewedIndex = null
        val visible = withTimeoutOrNull(1_500) {
            snapshotFlow { gridState.layoutInfo.visibleItemsInfo.map { it.index } }.first { it.isNotEmpty() }
        }
        val target = layout.gridOfMedia(idx)
        if (visible == null || target !in visible.first()..visible.last()) gridState.scrollToItem(target)
    }

    val voice = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
        if (r.resultCode == Activity.RESULT_OK) {
            r.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()?.let { vm.text.value = it }
        }
    }
    val trash = rememberLauncherForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { r ->
        if (r.resultCode == Activity.RESULT_OK) {
            vm.clearSelection()
            vm.refresh()
        }
    }

    // Comandi: conferme di sistema, condivisione, messaggi
    val busy by vm.busy.collectAsStateWithLifecycle()
    var addToAlbum by remember { mutableStateOf(false) }
    val confirmLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { r ->
        vm.commandConfirmed(r.resultCode == Activity.RESULT_OK)
    }
    LaunchedEffect(Unit) {
        vm.effects.collect { e ->
            when (e) {
                is CommandEffect.Message -> Toast.makeText(ctx, e.text, Toast.LENGTH_LONG).show()
                is CommandEffect.OpenAlbum -> { Toast.makeText(ctx, e.text, Toast.LENGTH_LONG).show(); onAlbum(e.albumId) }
                is CommandEffect.Share -> {
                    val send = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                        type = "*/*"
                        putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(e.uris))
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    ctx.startActivity(Intent.createChooser(send, L("Condividi")))
                }
                is CommandEffect.Confirm -> confirmLauncher.launch(IntentSenderRequest.Builder(e.sender).build())
            }
        }
    }
    if (addToAlbum) {
        AddToAlbumDialog(vm, onDismiss = { addToAlbum = false }) { name ->
            addToAlbum = false
            vm.addSelectionToAlbum(name) { Toast.makeText(ctx, it, Toast.LENGTH_LONG).show() }
        }
    }

    Scaffold(
        topBar = {
            if (selecting) {
                TopAppBar(
                    title = { Text(Format.plural(selection.size, "selezionato", "selezionati")) },
                    navigationIcon = { IconButton(onClick = { vm.clearSelection() }) { Icon(Icons.Filled.Close, L("Annulla")) } },
                    actions = {
                        val all = selection.size >= items.itemCount
                        IconButton(onClick = { if (all) vm.clearSelection() else vm.selectAll() }) {
                            Icon(if (all) Icons.Filled.Deselect else Icons.Filled.SelectAll, if (all) L("Deseleziona tutto") else L("Seleziona tutto"))
                        }
                        IconButton(onClick = { addToAlbum = true }) { Icon(Icons.Filled.LibraryAdd, L("Aggiungi a un album")) }
                        IconButton(onClick = {
                            if (selection.size > MAX_SHARE) {
                                Toast.makeText(ctx, L("Puoi condividere al massimo %s file alla volta", Format.count(MAX_SHARE)), Toast.LENGTH_LONG).show()
                                return@IconButton
                            }
                            val uris = ArrayList(vm.selectedUris())
                            val send = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                                type = "*/*"
                                putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            ctx.startActivity(Intent.createChooser(send, L("Condividi")))
                        }) { Icon(Icons.Filled.Share, L("Condividi")) }
                        IconButton(onClick = {
                            if (selection.size > MAX_TRASH) {
                                Toast.makeText(ctx, L("Per sicurezza puoi spostare nel cestino al massimo %s file alla volta", Format.count(MAX_TRASH)), Toast.LENGTH_LONG).show()
                                return@IconButton
                            }
                            val pi = MediaStore.createTrashRequest(ctx.contentResolver, vm.selectedUris(), true)
                            trash.launch(IntentSenderRequest.Builder(pi.intentSender).build())
                        }) { Icon(Icons.Filled.Delete, L("Sposta nel cestino")) }
                    },
                )
            } else {
                Column(Modifier.statusBarsPadding().padding(horizontal = 12.dp, vertical = 8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        TextField(
                            value = text,
                            onValueChange = { vm.text.value = it },
                            modifier = Modifier.weight(1f).onFocusChanged { searchFocused = it.isFocused },
                            placeholder = { Text(L("Cerca o chiedi… es. «mare in Sicilia 2024»"), maxLines = 1, overflow = TextOverflow.Ellipsis) },
                            leadingIcon = { Icon(Icons.Filled.Search, null) },
                            trailingIcon = {
                                if (text.isNotEmpty()) {
                                    IconButton(onClick = { vm.text.value = "" }) { Icon(Icons.Filled.Close, L("Cancella")) }
                                } else {
                                    IconButton(onClick = {
                                        val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                                            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                                            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "it-IT")
                                            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                                            putExtra(RecognizerIntent.EXTRA_PROMPT, L("Cosa cerchi?"))
                                        }
                                        runCatching { voice.launch(i) }
                                    }) { Icon(Icons.Filled.Mic, L("Detta")) }
                                }
                            },
                            singleLine = true,
                            shape = RoundedCornerShape(28.dp),
                            colors = TextFieldDefaults.colors(
                                focusedIndicatorColor = Color.Transparent,
                                unfocusedIndicatorColor = Color.Transparent,
                                focusedContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
                                unfocusedContainerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
                            ),
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                            keyboardActions = KeyboardActions(onSearch = { focus.clearFocus() }),
                        )
                        IconButton(onClick = onAlbums) { Icon(Icons.Filled.PhotoLibrary, L("Album")) }
                        IconButton(onClick = onPeople) { Icon(Icons.Filled.People, L("Tutte le persone")) }
                        IconButton(onClick = onSettings) { Icon(Icons.Filled.Settings, L("Impostazioni")) }
                    }
                    FilterRow(vm, onPeople)
                }
            }
        },
    ) { padding ->
        Column(Modifier.padding(padding).fillMaxSize()) {
            // Avvisi
            if (killed) {
                Banner(
                    L("Il sistema ha interrotto il riconoscimento. Su HyperOS serve attivare l'avvio automatico."),
                    action = L("Risolvi"), onAction = onBatteryGuide, onDismiss = { vm.dismissKilledBanner() },
                )
            } else if (vm.needsBatterySetup && analysis.pending > 0) {
                Banner(
                    L("Per non far fermare il riconoscimento, attiva «Avvio automatico» e togli le restrizioni batteria."),
                    action = L("Mostrami come"), onAction = onBatteryGuide, onDismiss = null,
                )
            }
            if (vm.partialAccess) {
                Banner(L("Hai concesso l'accesso solo ad alcune foto. Per vedere tutto l'archivio consenti l'accesso completo."), action = null, onAction = {}, onDismiss = null)
            }
            AnalysisCard(analysis, onNow = { vm.analyzeNow() }, onStop = { vm.stopAnalysis() }, onDetails = onStats)
            busy?.let { Banner(it, action = null, onAction = {}, onDismiss = null) }
            search.command?.let { pc -> CommandCard(pc, busy = busy != null, onRun = { focus.clearFocus(); vm.runCommand() }, onCancel = { vm.clearAll() }) }

            // Cosa ho capito
            if (search.understood.isNotEmpty() || search.notice != null) {
                Column(Modifier.padding(horizontal = 12.dp, vertical = 4.dp)) {
                    if (search.understood.isNotEmpty()) {
                        Row(Modifier.horizontalScroll(rememberScrollState()), verticalAlignment = Alignment.CenterVertically) {
                            Text(L("Ho capito: "), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
                            search.understood.forEach {
                                AssistChip(onClick = {}, label = { Text(it) }, modifier = Modifier.padding(end = 6.dp))
                            }
                        }
                    }
                    search.notice?.let {
                        Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
            if (search.resultCount >= 0 && (text.isNotEmpty() || !chips.isEmpty)) {
                Text(
                    Format.plural(search.resultCount, "risultato", "risultati"),
                    Modifier.padding(horizontal = 16.dp, vertical = 2.dp),
                    style = MaterialTheme.typography.labelMedium,
                )
            }

            if (items.itemCount == 0 && search.resultCount == 0) {
                EmptyState(searching = text.isNotEmpty() || !chips.isEmpty, analysis = analysis)
            } else {
                MediaGrid(
                    items = items,
                    state = gridState,
                    layout = layout,
                    months = sections.map { it.month },
                    fullMonths = fullMonths,
                    onToggleMonth = { vm.toggleMonth(it) },
                    columns = settings.gridColumns,
                    selection = selection,
                    onColumnsChange = { vm.settings.setGridColumns(it) },
                    onClick = { index, m ->
                        if (selecting) vm.toggleSelection(m) else onOpen(index)
                    },
                    onLongClick = { m -> vm.toggleSelection(m) },
                )
            }
        }
    }
}

@Composable
private fun FilterRow(vm: GalleryViewModel, onPeople: () -> Unit) {
    val chips by vm.chips.collectAsStateWithLifecycle()
    val options by vm.options.collectAsStateWithLifecycle()
    Row(
        Modifier.horizontalScroll(rememberScrollState()).padding(top = 6.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        FilterChip(selected = chips.mediaType == MediaTypeFilter.PHOTOS, onClick = { vm.toggleType(MediaTypeFilter.PHOTOS) }, label = { Text(L("Foto")) })
        FilterChip(selected = chips.mediaType == MediaTypeFilter.VIDEOS, onClick = { vm.toggleType(MediaTypeFilter.VIDEOS) }, label = { Text(L("Video")) })
        FilterChip(selected = chips.favoritesOnly, onClick = { vm.toggleFavorites() }, label = { Text(L("Preferiti")) })
        DropChip(L("Persone"), chips.people.size) { close ->
            if (options.people.isEmpty()) {
                DropdownMenuItem(text = { Text(L("Nessuna persona con un nome, per ora")) }, onClick = {}, enabled = false)
            }
            options.people.forEach { p ->
                DropdownMenuItem(
                    text = { Text("👤  ${p.name}") },
                    trailingIcon = { if (chips.people.any { it.id == p.id }) Icon(Icons.Filled.CheckCircle, null) },
                    onClick = { vm.togglePerson(p) },
                )
            }
            HorizontalDivider()
            DropdownMenuItem(text = { Text(L("Tutte le persone…")) }, onClick = { close(); onPeople() })
        }
        DropChip(L("Categorie"), chips.concepts.size) { close ->
            Vocabulary.concepts.forEach { c ->
                DropdownMenuItem(
                    text = { Text("${c.emoji}  ${c.name}") },
                    trailingIcon = { if (chips.concepts.any { it.id == c.id }) Icon(Icons.Filled.CheckCircle, null) },
                    onClick = { vm.toggleConcept(c) },
                )
            }
        }
        DropChip(L("Luoghi"), chips.places.size) { _ ->
            if (options.places.isEmpty()) {
                DropdownMenuItem(text = { Text(L("I luoghi compaiono man mano che le foto vengono analizzate")) }, onClick = {}, enabled = false)
            }
            options.places.forEach { p ->
                val prefix = when (p.level) { PlaceLevel.COUNTRY -> "🌍"; PlaceLevel.REGION -> "🗺️"; PlaceLevel.CITY -> "📍" }
                DropdownMenuItem(
                    text = { Text("$prefix  ${p.value}") },
                    trailingIcon = { if (p in chips.places) Icon(Icons.Filled.CheckCircle, null) },
                    onClick = { vm.togglePlace(p) },
                )
            }
        }
        DropChip(L("Data"), if (chips.dateRange != null) 1 else 0) { close ->
            DropdownMenuItem(text = { Text(L("Qualsiasi")) }, onClick = { vm.setYear(null); close() })
            options.years.forEach { y ->
                DropdownMenuItem(text = { Text(y) }, onClick = { vm.setYear(y); close() })
            }
        }
        DropChip(L("Provenienza"), chips.sources.size) { _ ->
            Source.entries.forEach { s ->
                DropdownMenuItem(
                    text = { Text(s.localized) },
                    trailingIcon = { if (s in chips.sources) Icon(Icons.Filled.CheckCircle, null) },
                    onClick = { vm.toggleSource(s) },
                )
            }
        }
    }
}

private const val MAX_SHARE = GalleryViewModel.MAX_SHARE
private const val MAX_TRASH = 2_000

@Composable
private fun DropChip(label: String, activeCount: Int, content: @Composable (close: () -> Unit) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        FilterChip(
            selected = activeCount > 0,
            onClick = { open = true },
            label = { Text(if (activeCount > 0) "$label ($activeCount)" else label) },
            trailingIcon = { Icon(Icons.Filled.ArrowDropDown, null) },
        )
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            content { open = false }
        }
    }
}

/** Il comando capito, con «Esegui»: niente succede senza questo tocco. */
@Composable
private fun CommandCard(pc: PendingCommand, busy: Boolean, onRun: () -> Unit, onCancel: () -> Unit) {
    Card(
        Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer),
    ) {
        Column(Modifier.padding(12.dp)) {
            Text(pc.command.title, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.onPrimaryContainer)
            val what = when {
                pc.problem != null -> pc.problem
                pc.count == 0 -> L("Album vuoto: potrai aggiungere i file dopo.")
                else -> L("Si applica ai %s qui sotto.", Format.plural(pc.count, "file", "file")) + when (pc.command.action) {
                    Action.MOVE_TO_FOLDER -> L(" Verranno spostati nella cartella Immagini/%s.", pc.command.target)
                    Action.TRASH -> L(" Il telefono chiederà conferma; dal cestino si recuperano per 30 giorni.")
                    Action.CREATE_ALBUM, Action.ADD_TO_ALBUM -> L(" I file restano dove sono.")
                    else -> ""
                }
            }
            Text(what, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onPrimaryContainer)
            Row(Modifier.fillMaxWidth().padding(top = 6.dp), horizontalArrangement = Arrangement.End) {
                TextButton(onClick = onCancel) { Text(L("Annulla")) }
                Spacer(Modifier.width(8.dp))
                Button(onClick = onRun, enabled = pc.runnable && !busy) { Text(L("Esegui")) }
            }
        }
    }
}

@Composable
private fun Banner(text: String, action: String?, onAction: () -> Unit, onDismiss: (() -> Unit)?) {
    Card(
        Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.tertiaryContainer),
    ) {
        Row(Modifier.padding(start = 16.dp, end = 4.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(text, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall)
            if (action != null) TextButton(onClick = onAction) { Text(action) }
            if (onDismiss != null) IconButton(onClick = onDismiss) { Icon(Icons.Filled.Close, L("Chiudi")) }
        }
    }
}

@Composable
private fun AnalysisCard(a: AnalysisUi, onNow: () -> Unit, onStop: () -> Unit, onDetails: () -> Unit) {
    AnimatedVisibility(visible = a.pending > 0 || a.running) {
        Card(
            onClick = onDetails,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp),
            colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.secondaryContainer),
        ) {
            Column(Modifier.padding(start = 16.dp, end = 8.dp, top = 10.dp, bottom = 4.dp)) {
                val title = when {
                    a.tooHot -> L("In pausa: il telefono è caldo")
                    a.running && a.facesPending > 0 && a.pending <= a.facesPending -> L("Ricerca dei volti in corso")
                    a.running -> L("Riconoscimento in corso")
                    a.waitingForCharge -> L("In attesa della ricarica")
                    else -> L("Da riconoscere")
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                        Text(
                            "${Format.count(a.analyzed)} di ${Format.count(a.total)}" +
                                (if (a.running) " · ${Format.eta(a.etaSeconds)}" else L(" · %s rimanenti", Format.count(a.pending))) +
                                (if (a.failed > 0) L(" · %s saltati", a.failed) else ""),
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                    if (a.running) TextButton(onClick = onStop) { Text(L("Pausa")) }
                    else TextButton(onClick = onNow) { Text(L("Analizza ora")) }
                }
                LinearProgressIndicator(
                    progress = { if (a.total > 0) (a.analyzed + a.failed).toFloat() / a.total else 0f },
                    modifier = Modifier.fillMaxWidth().padding(end = 8.dp, bottom = 8.dp),
                )
            }
        }
    }
}

@Composable
private fun EmptyState(searching: Boolean, analysis: AnalysisUi) {
    Column(Modifier.fillMaxSize().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text(if (searching) "🔎" else "🖼️", fontSize = 48.sp)
        Spacer(Modifier.height(12.dp))
        Text(
            if (searching) L("Nessun risultato") else L("Nessuna foto o video trovati"),
            style = MaterialTheme.typography.titleLarge,
        )
        Spacer(Modifier.height(8.dp))
        Text(
            when {
                searching && analysis.pending > 0 ->
                    L("Ho riconosciuto finora %s file su %s: i risultati cresceranno man mano. Prova anche parole diverse, ad esempio «spiaggia» invece di «mare».", Format.count(analysis.analyzed), Format.count(analysis.total))
                searching -> L("Prova con parole diverse o togli qualche filtro.")
                else -> L("Scatta qualche foto: comparirà qui automaticamente.")
            },
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun MediaGrid(
    items: LazyPagingItems<MediaEntity>,
    state: LazyGridState,
    layout: SectionLayout,
    months: List<String>,
    fullMonths: Set<String>,
    onToggleMonth: (String) -> Unit,
    columns: Int,
    selection: Set<Long>,
    onColumnsChange: (Int) -> Unit,
    onClick: (Int, MediaEntity) -> Unit,
    onLongClick: (MediaEntity) -> Unit,
) {
    val haptics = LocalHapticFeedback.current
    var zoomAccum by remember { mutableFloatStateOf(1f) }
    val currentColumns by androidx.compose.runtime.rememberUpdatedState(columns)

    Box(Modifier.fillMaxSize()) {
        LazyVerticalGrid(
            columns = GridCells.Fixed(columns),
            state = state,
            contentPadding = PaddingValues(bottom = 24.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp),
            modifier = Modifier
                .fillMaxSize()
                // Pizzica con due dita per cambiare la dimensione delle miniature
                .pointerInput(Unit) {
                    awaitEachGesture {
                        awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                        zoomAccum = 1f
                        do {
                            val event = awaitPointerEvent(PointerEventPass.Initial)
                            if (event.changes.count { it.pressed } >= 2) {
                                zoomAccum *= event.calculateZoom()
                                event.changes.forEach { it.consume() }
                                if (zoomAccum > 1.3f && currentColumns > com.stafir.app.AppSettings.MIN_COLUMNS) {
                                    onColumnsChange(currentColumns - 1); zoomAccum = 1f
                                    haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                } else if (zoomAccum < 0.75f && currentColumns < com.stafir.app.AppSettings.MAX_COLUMNS) {
                                    onColumnsChange(currentColumns + 1); zoomAccum = 1f
                                    haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                }
                            }
                        } while (event.changes.any { it.pressed })
                    }
                },
        ) {
            val key = items.itemKey { it.id }
            val cell: @Composable (Int) -> Unit = { index ->
                // durante un cambio di risultati la griglia può chiedere per un attimo una posizione che non c'è più
                val m = if (index < items.itemCount) items[index] else null
                if (m == null) {
                    Box(Modifier.aspectRatio(1f).background(MaterialTheme.colorScheme.surfaceContainer))
                } else {
                    GridCell(
                        m = m,
                        selected = m.id in selection,
                        selecting = selection.isNotEmpty(),
                        modifier = Modifier.combinedClickable(
                            onClick = { onClick(index, m) },
                            onLongClick = {
                                haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                onLongClick(m)
                            },
                        ),
                    )
                }
            }
            // leggere itemCount qui fa ricostruire la griglia appena cambia il numero di risultati
            if (!layout.headers || layout.mediaCount != items.itemCount) {
                items(count = items.itemCount, key = key, contentType = { "media" }) { index -> cell(index) }
            } else {
                for (s in 0 until layout.sectionCount) {
                    val start = layout.start(s)
                    val month = months.getOrNull(s) ?: continue
                    item(key = "mese:$month", span = { GridItemSpan(maxLineSpan) }, contentType = "header") {
                        MonthHeader(
                            label = Format.monthKey(month),
                            count = layout.count(s),
                            selecting = selection.isNotEmpty(),
                            selected = month in fullMonths,
                            onToggle = { onToggleMonth(month) },
                        )
                    }
                    items(count = layout.count(s), key = { i -> key(start + i) }, contentType = { "media" }) { i -> cell(start + i) }
                }
            }
        }
        val label: (Int) -> String = { grid ->
            if (layout.headers) months.getOrNull(layout.sectionOfGrid(grid))?.let { Format.monthKey(it) } ?: ""
            else items.itemSnapshotList.getOrNull(layout.mediaOfGrid(grid))?.let { Format.monthYear(it.dateTaken) } ?: ""
        }
        var dragging by remember { mutableStateOf(false) }
        MonthPill(state, layout, label, hidden = dragging, modifier = Modifier.align(Alignment.TopCenter))
        FastScroller(layout.gridCount, state, label, onDragging = { dragging = it }, modifier = Modifier.align(Alignment.CenterEnd))
        JumpButtons(state, layout.gridCount, Modifier.align(Alignment.BottomEnd).padding(end = if (layout.gridCount >= 200) 44.dp else 16.dp, bottom = 16.dp))
    }
}

/** Intestazione di un mese nella griglia; in selezione permette di scegliere tutto il mese. */
@Composable
private fun MonthHeader(label: String, count: Int, selecting: Boolean, selected: Boolean, onToggle: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().height(44.dp).padding(start = 12.dp, end = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
        Text(Format.count(count), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        if (selecting) {
            IconButton(onClick = onToggle) {
                Icon(
                    if (selected) Icons.Filled.CheckCircle else Icons.Outlined.Circle,
                    if (selected) L("Deseleziona il mese %s", label) else L("Seleziona il mese %s", label),
                    tint = if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        } else {
            Spacer(Modifier.width(12.dp))
        }
    }
}

/** Mentre scorri, in alto compare il mese e l'anno che stai guardando. */
@Composable
private fun MonthPill(state: LazyGridState, layout: SectionLayout, label: (Int) -> String, hidden: Boolean, modifier: Modifier) {
    var visible by remember { mutableStateOf(false) }
    LaunchedEffect(state.isScrollInProgress) {
        if (state.isScrollInProgress) visible = true else { delay(1_200); visible = false }
    }
    val first by remember { derivedStateOf { state.firstVisibleItemIndex } }
    val text = if (layout.gridCount > 0) label(first) else ""
    AnimatedVisibility(visible && !hidden && text.isNotEmpty() && first > 0, enter = fadeIn(), exit = fadeOut(), modifier = modifier.padding(top = 8.dp)) {
        Surface(shape = RoundedCornerShape(16.dp), color = MaterialTheme.colorScheme.inverseSurface, shadowElevation = 4.dp) {
            Text(text, Modifier.padding(horizontal = 14.dp, vertical = 6.dp), color = MaterialTheme.colorScheme.inverseOnSurface, style = MaterialTheme.typography.labelLarge)
        }
    }
}

/** Pulsanti per saltare subito all'inizio (più recenti) o alla fine (più vecchi). */
@Composable
private fun JumpButtons(state: LazyGridState, count: Int, modifier: Modifier) {
    if (count < 60) return
    val scope = rememberCoroutineScope()
    val canUp by remember { derivedStateOf { state.firstVisibleItemIndex > 0 } }
    val canDown by remember { derivedStateOf { state.canScrollForward } }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp), horizontalAlignment = Alignment.End) {
        AnimatedVisibility(canUp, enter = fadeIn(), exit = fadeOut()) {
            SmallFloatingActionButton(onClick = { scope.launch { state.scrollToItem(0) } }) {
                Icon(Icons.Filled.VerticalAlignTop, L("Vai all'inizio"))
            }
        }
        AnimatedVisibility(canDown, enter = fadeIn(), exit = fadeOut()) {
            SmallFloatingActionButton(onClick = { scope.launch { state.scrollToItem(count - 1) } }) {
                Icon(Icons.Filled.VerticalAlignBottom, L("Vai alla fine"))
            }
        }
    }
}

@Composable
private fun GridCell(m: MediaEntity, selected: Boolean, selecting: Boolean, modifier: Modifier) {
    Box(modifier.aspectRatio(1f).background(MaterialTheme.colorScheme.surfaceContainer)) {
        AsyncImage(
            model = Thumb(m.id, m.isVideo, m.dateModified),
            contentDescription = m.displayName,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize().padding(if (selected) 10.dp else 0.dp),
        )
        if (m.isVideo) {
            Row(
                Modifier.align(Alignment.BottomEnd).padding(4.dp)
                    .background(Color.Black.copy(alpha = 0.5f), RoundedCornerShape(6.dp))
                    .padding(horizontal = 4.dp, vertical = 1.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Filled.PlayArrow, null, tint = Color.White, modifier = Modifier.size(12.dp))
                Text(Format.duration(m.durationMs), color = Color.White, fontSize = 10.sp)
            }
        }
        if (m.isFavorite) {
            Icon(Icons.Filled.Favorite, null, tint = Color.White, modifier = Modifier.align(Alignment.BottomStart).padding(4.dp).size(14.dp))
        }
        if (selecting) {
            Icon(
                if (selected) Icons.Filled.CheckCircle else Icons.Outlined.Circle,
                null,
                tint = if (selected) MaterialTheme.colorScheme.primary else Color.White,
                modifier = Modifier.align(Alignment.TopStart).padding(6.dp).size(22.dp)
                    .background(if (selected) Color.White else Color.Transparent, CircleShape),
            )
        }
    }
}

/** Barra laterale da trascinare per scorrere velocemente decine di migliaia di elementi, con la data. */
@Composable
private fun FastScroller(count: Int, state: LazyGridState, label: (Int) -> String, onDragging: (Boolean) -> Unit, modifier: Modifier) {
    if (count < 200) return
    val scope = rememberCoroutineScope()
    var size by remember { mutableStateOf(IntSize.Zero) }
    var dragging by remember { mutableStateOf(false) }
    var fraction by remember { mutableFloatStateOf(0f) }
    val density = LocalDensity.current
    val shownFraction = if (dragging) fraction else state.firstVisibleItemIndex.toFloat() / count
    val thumbH = with(density) { 48.dp.toPx() }

    Box(
        modifier
            .fillMaxHeight(0.9f)
            .width(36.dp)
            .onSizeChanged { size = it }
            .pointerInput(count) {
                detectVerticalDragGestures(
                    onDragStart = { o -> dragging = true; onDragging(true); fraction = (o.y / size.height).coerceIn(0f, 1f) },
                    onDragEnd = { dragging = false; onDragging(false) },
                    onDragCancel = { dragging = false; onDragging(false) },
                ) { change, _ ->
                    change.consume()
                    fraction = (change.position.y / size.height).coerceIn(0f, 1f)
                    scope.launch { state.scrollToItem((fraction * (count - 1)).roundToInt()) }
                }
            },
    ) {
        val y = (shownFraction * (size.height - thumbH)).roundToInt().coerceAtLeast(0)
        Surface(
            modifier = Modifier.align(Alignment.TopEnd).offset { IntOffset(0, y) }.padding(end = 2.dp).width(6.dp).height(48.dp),
            shape = RoundedCornerShape(3.dp),
            color = MaterialTheme.colorScheme.primary.copy(alpha = if (dragging) 1f else 0.5f),
        ) {}
        if (dragging) {
            val idx = (fraction * (count - 1)).roundToInt()
            val label = label(idx).ifEmpty { "…" }
            Surface(
                modifier = Modifier.align(Alignment.TopEnd).offset { IntOffset(-with(density) { 44.dp.roundToPx() }, y) },
                shape = RoundedCornerShape(16.dp),
                color = MaterialTheme.colorScheme.primaryContainer,
                shadowElevation = 4.dp,
            ) { Text(label, Modifier.padding(horizontal = 12.dp, vertical = 6.dp), style = MaterialTheme.typography.labelLarge) }
        }
    }
}
