package com.stafir.app.ui.viewer

import com.stafir.domain.name

import com.stafir.domain.L

import android.widget.Toast
import android.app.Activity
import android.content.Intent
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DropdownMenu
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.Wallpaper
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Edit
import android.net.Uri
import android.provider.MediaStore
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.ImageSearch
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.LibraryAdd
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SuggestionChip
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.paging.compose.collectAsLazyPagingItems
import coil3.compose.AsyncImage
import coil3.compose.SubcomposeAsyncImage
import coil3.request.ImageRequest
import com.stafir.app.StafirApp
import com.stafir.app.ui.GalleryViewModel
import com.stafir.app.ui.albums.AddToAlbumDialog
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stafir.app.ui.common.Format
import com.stafir.app.ui.common.Thumb
import com.stafir.core.db.MediaEntity
import com.stafir.core.db.MediaLabelEntity
import com.stafir.core.media.contentUri
import com.stafir.domain.Source
import com.stafir.domain.Vocabulary
import kotlinx.coroutines.flow.first
import androidx.compose.runtime.snapshotFlow
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.ui.text.style.TextOverflow
import com.stafir.app.ui.common.FaceThumb
import com.stafir.app.ui.people.FaceCircle
import com.stafir.app.ui.people.NameDialog
import com.stafir.core.db.FaceWithPerson
import com.stafir.core.db.PersonName

/** Visualizzatore a schermo intero: scorri tra le foto, pizzica per ingrandire, tocca per i comandi. */
@Composable
fun ViewerScreen(
    vm: GalleryViewModel,
    startIndex: Int,
    onBack: () -> Unit,
    onPerson: (Long) -> Unit,
    personId: Long? = null,
    onEdit: (Long) -> Unit = {},
    albumId: Long? = null,
) {
    val source = remember(personId, albumId) {
        when {
            personId != null -> vm.personPaging(personId)
            albumId != null -> vm.albumPaging(albumId)
            else -> vm.paging
        }
    }
    val items = source.collectAsLazyPagingItems()
    // Aspetta che la lista sia pronta prima di posizionarsi sulla foto scelta
    var ready by remember { mutableStateOf(items.itemCount > startIndex) }
    LaunchedEffect(Unit) {
        snapshotFlow { items.itemCount }.first { it > startIndex }
        ready = true
    }
    if (!ready) {
        Box(Modifier.fillMaxSize().background(Color.Black), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
        return
    }
    val pager = rememberPagerState(initialPage = startIndex) { items.itemCount }
    LaunchedEffect(pager) {
        snapshotFlow { pager.currentPage }.collect { if (personId == null && albumId == null) vm.lastViewedIndex = it }
    }
    var chrome by remember { mutableStateOf(true) }
    var info by remember { mutableStateOf<MediaEntity?>(null) }
    var lensAsk by remember { mutableStateOf<MediaEntity?>(null) }
    var moreMenu by remember { mutableStateOf(false) }
    var albumFor by remember { mutableStateOf<Long?>(null) }
    val ctx = LocalContext.current
    albumFor?.let { id ->
        AddToAlbumDialog(vm, onDismiss = { albumFor = null }) { name ->
            albumFor = null
            vm.addToAlbum(name, listOf(id)) { Toast.makeText(ctx, it, Toast.LENGTH_SHORT).show() }
        }
    }
    val requestLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { r ->
        if (r.resultCode == Activity.RESULT_OK) vm.refresh()
    }

    Box(Modifier.fillMaxSize().background(Color.Black)) {
        HorizontalPager(state = pager, beyondViewportPageCount = 1, modifier = Modifier.fillMaxSize()) { page ->
            val m = items[page]
            if (m == null) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            } else if (m.isVideo) {
                if (pager.currentPage == page) {
                    VideoPlayer(m.contentUri(), playing = true, modifier = Modifier.fillMaxSize())
                } else {
                    AsyncImage(Thumb(m.id, true, m.dateModified), null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
                }
            } else {
                Zoomable(onTap = { chrome = !chrome }) {
                    FullImage(m)
                }
            }
        }

        val current = items.itemSnapshotList.getOrNull(pager.currentPage)
        AnimatedVisibility(chrome, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.align(Alignment.TopCenter)) {
            Row(
                Modifier.fillMaxWidth()
                    .background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.6f), Color.Transparent)))
                    .statusBarsPadding().padding(4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L("Indietro"), tint = Color.White) }
                Column(Modifier.weight(1f)) {
                    current?.let {
                        Text(Format.dateLong(it.dateTaken), color = Color.White, style = MaterialTheme.typography.titleSmall)
                        listOfNotNull(it.city, it.country).joinToString(", ").takeIf { s -> s.isNotEmpty() }?.let { place ->
                            Text(place, color = Color.White.copy(alpha = 0.8f), style = MaterialTheme.typography.bodySmall)
                        }
                    }
                }
                current?.let { m ->
                    Box {
                        IconButton(onClick = { moreMenu = true }) { Icon(Icons.Filled.MoreVert, L("Altre azioni"), tint = Color.White) }
                        DropdownMenu(expanded = moreMenu, onDismissRequest = { moreMenu = false }) {
                            if (!m.isVideo) {
                                DropdownMenuItem(
                                    text = { Text(L("Modifica con un'altra app…")) },
                                    leadingIcon = { Icon(Icons.Filled.Edit, null) },
                                    onClick = { moreMenu = false; openWith(ctx, m, Intent.ACTION_EDIT, L("Modifica con…")) },
                                )
                            }
                            DropdownMenuItem(
                                text = { Text(L("Apri con un'altra app…")) },
                                leadingIcon = { Icon(Icons.AutoMirrored.Filled.OpenInNew, null) },
                                onClick = { moreMenu = false; openWith(ctx, m, Intent.ACTION_VIEW, L("Apri con…")) },
                            )
                            if (!m.isVideo) {
                                DropdownMenuItem(
                                    text = { Text(L("Usa come… (sfondo, foto del contatto)")) },
                                    leadingIcon = { Icon(Icons.Filled.Wallpaper, null) },
                                    onClick = { moreMenu = false; openWith(ctx, m, Intent.ACTION_ATTACH_DATA, L("Usa come…")) },
                                )
                            }
                            DropdownMenuItem(
                                text = { Text(L("Condividi…")) },
                                leadingIcon = { Icon(Icons.Filled.Share, null) },
                                onClick = { moreMenu = false; share(ctx, m) },
                            )
                            DropdownMenuItem(
                                text = { Text(L("Aggiungi a un album…")) },
                                leadingIcon = { Icon(Icons.Filled.LibraryAdd, null) },
                                onClick = { moreMenu = false; albumFor = m.id },
                            )
                        }
                    }
                }
            }
        }
        AnimatedVisibility(chrome && current != null, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.align(Alignment.BottomCenter)) {
            val m = current ?: return@AnimatedVisibility
            Row(
                Modifier.fillMaxWidth()
                    .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.6f))))
                    .navigationBarsPadding().padding(8.dp),
                horizontalArrangement = Arrangement.SpaceEvenly,
            ) {
                IconButton(onClick = { share(ctx, m) }) { Icon(Icons.Filled.Share, L("Condividi"), tint = Color.White) }
                IconButton(onClick = {
                    val pi = MediaStore.createFavoriteRequest(ctx.contentResolver, listOf(m.contentUri()), !m.isFavorite)
                    requestLauncher.launch(IntentSenderRequest.Builder(pi.intentSender).build())
                }) {
                    Icon(if (m.isFavorite) Icons.Filled.Favorite else Icons.Filled.FavoriteBorder, L("Preferito"), tint = Color.White)
                }
                IconButton(onClick = { onEdit(m.id) }) {
                    Icon(Icons.Filled.Edit, if (m.isVideo) L("Modifica (taglia il video)") else L("Modifica"), tint = Color.White)
                }
                if (!m.isVideo) {
                    IconButton(onClick = {
                        if (vm.settings.lensConfirmed) openInLens(ctx, m) else lensAsk = m
                    }) { Icon(Icons.Filled.ImageSearch, L("Cerca con Google Lens"), tint = Color.White) }
                }
                IconButton(onClick = { info = m }) { Icon(Icons.Filled.Info, L("Informazioni"), tint = Color.White) }
                IconButton(onClick = {
                    val pi = MediaStore.createTrashRequest(ctx.contentResolver, listOf(m.contentUri()), true)
                    requestLauncher.launch(IntentSenderRequest.Builder(pi.intentSender).build())
                }) { Icon(Icons.Filled.Delete, L("Sposta nel cestino"), tint = Color.White) }
            }
        }
    }
    info?.let { InfoSheet(vm, it, onDismiss = { info = null }, onPerson = { id -> info = null; onPerson(id) }) }
    lensAsk?.let { m ->
        AlertDialog(
            onDismissRequest = { lensAsk = null },
            icon = { Icon(Icons.Filled.ImageSearch, null) },
            title = { Text(L("Cerca con Google Lens")) },
            text = {
                Text(
                    L("La foto viene aperta in Google Lens per cercare cosa contiene (oggetti, luoghi, testi, prodotti). ") +
                        L("Per farlo la foto viene inviata a Google: Stafir invece non usa internet e non manda nulla da solo."),
                )
            },
            confirmButton = {
                TextButton(onClick = { vm.settings.lensConfirmed = true; lensAsk = null; openInLens(ctx, m) }) { Text(L("Apri Google Lens")) }
            },
            dismissButton = { TextButton(onClick = { lensAsk = null }) { Text(L("Annulla")) } },
        )
    }
}

/**
 * Apre la foto direttamente in Google Lens (dentro l'app Google), senza passare dal menu Condividi.
 * Se Lens non c'è, ripiega sul menu Condividi dove si può scegliere un'altra app.
 */
private fun openInLens(ctx: android.content.Context, m: MediaEntity) {
    fun send() = Intent(Intent.ACTION_SEND).apply {
        type = m.mimeType ?: "image/*"
        putExtra(Intent.EXTRA_STREAM, m.contentUri())
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    val attempts = listOf(
        send().setClassName(GOOGLE_APP, "com.google.android.apps.search.lens.LensShareEntryPointActivity"),
        send().setPackage("com.google.ar.lens"),
        send().setPackage(GOOGLE_APP),
    )
    for (intent in attempts) {
        try {
            ctx.startActivity(intent)
            return
        } catch (_: android.content.ActivityNotFoundException) {
        } catch (_: SecurityException) {
        }
    }
    android.widget.Toast.makeText(ctx, L("Google Lens non è installato: scegli un'app per cercare la foto"), android.widget.Toast.LENGTH_LONG).show()
    ctx.startActivity(Intent.createChooser(send(), L("Cerca la foto con…")))
}

private const val GOOGLE_APP = "com.google.android.googlequicksearchbox"

@Composable
private fun FullImage(m: MediaEntity) {
    val ctx = LocalContext.current
    // Prima la miniatura (istantanea), poi l'immagine in alta qualità
    SubcomposeAsyncImage(
        model = ImageRequest.Builder(ctx).data(m.contentUri()).size(3072).build(),
        contentDescription = m.displayName,
        contentScale = ContentScale.Fit,
        modifier = Modifier.fillMaxSize(),
        loading = {
            AsyncImage(Thumb(m.id, false, m.dateModified), null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
        },
        error = {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(L("Impossibile aprire questo file: potrebbe essere danneggiato."), color = Color.White, modifier = Modifier.padding(32.dp))
            }
        },
    )
}

/** Passa la foto o il video a un'altra app (modifica, apertura, sfondo…), scegliendo dall'elenco di Android. */
private fun openWith(ctx: android.content.Context, m: MediaEntity, action: String, title: String) {
    val intent = Intent(action).apply {
        setDataAndType(m.contentUri(), m.mimeType ?: if (m.isVideo) "video/*" else "image/*")
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (action == Intent.ACTION_ATTACH_DATA) putExtra("mimeType", m.mimeType ?: "image/*")
    }
    try {
        ctx.startActivity(Intent.createChooser(intent, title))
    } catch (_: Exception) {
        android.widget.Toast.makeText(ctx, L("Nessuna app disponibile per questa azione"), android.widget.Toast.LENGTH_LONG).show()
    }
}

private fun share(ctx: android.content.Context, m: MediaEntity) {
    val send = Intent(Intent.ACTION_SEND).apply {
        type = m.mimeType ?: if (m.isVideo) "video/*" else "image/*"
        putExtra(Intent.EXTRA_STREAM, m.contentUri())
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    ctx.startActivity(Intent.createChooser(send, L("Condividi")))
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun InfoSheet(vm: GalleryViewModel, start: MediaEntity, onDismiss: () -> Unit, onPerson: (Long) -> Unit) {
    val ctx = LocalContext.current
    val m by produceState(start, start.id) { value = vm.mediaById(start.id) ?: start }
    val labels by produceState<List<MediaLabelEntity>>(emptyList(), start.id) { value = vm.labelsFor(start.id) }
    var facesVersion by remember { mutableStateOf(0) }
    val faces by produceState<List<FaceWithPerson>>(emptyList(), start.id, facesVersion) { value = vm.facesOf(start.id) }
    var chosenFace by remember { mutableStateOf<FaceWithPerson?>(null) }

    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(Modifier.padding(horizontal = 20.dp).padding(bottom = 24.dp).verticalScroll(rememberScrollState())) {
            Text(m.displayName, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(8.dp))
            InfoLine(L("Data"), Format.dateLong(m.dateTaken))
            InfoLine(L("Dimensioni"), "${m.width} × ${m.height} · ${Format.bytes(m.sizeBytes)}")
            if (m.isVideo) InfoLine(L("Durata"), Format.duration(m.durationMs))
            InfoLine(L("Cartella"), m.relativePath)
            InfoLine(L("Provenienza"), runCatching { Source.valueOf(m.source).localized }.getOrDefault(m.source))
            m.mimeType?.let { InfoLine(L("Formato"), it) }
            val place = listOfNotNull(m.city, m.region, m.country).joinToString(", ")
            if (place.isNotEmpty()) InfoLine(L("Luogo"), place)
            if (m.latitude != null && m.longitude != null) {
                TextButton(onClick = {
                    val geo = Uri.parse("geo:${m.latitude},${m.longitude}?q=${m.latitude},${m.longitude}")
                    runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, geo)) }
                }) {
                    Icon(Icons.Filled.Map, null)
                    Spacer(Modifier.width(8.dp))
                    Text(L("Apri sulla mappa"))
                }
            }
            if (faces.isNotEmpty()) {
                HorizontalDivider(Modifier.padding(vertical = 12.dp))
                Text(L("Persone"), style = MaterialTheme.typography.titleSmall)
                Spacer(Modifier.height(6.dp))
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    faces.forEach { f ->
                        Column(Modifier.width(76.dp).clickable { chosenFace = f }, horizontalAlignment = Alignment.CenterHorizontally) {
                            FaceCircle(f.thumb(m), 64)
                            Text(
                                f.personName ?: L("Senza nome"), maxLines = 1, overflow = TextOverflow.Ellipsis,
                                style = MaterialTheme.typography.labelMedium,
                                color = if (f.personName == null) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface,
                            )
                        }
                    }
                }
                Text(L("Tocca un volto per dargli un nome o correggerlo."), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.outline)
            }
            HorizontalDivider(Modifier.padding(vertical = 12.dp))
            when (m.analysisState) {
                0 -> Text(L("Non ancora analizzata: lo sarà a breve."), color = MaterialTheme.colorScheme.onSurfaceVariant)
                -1 -> Text(L("Saltata: %s", m.analysisError ?: L("file non leggibile")), color = MaterialTheme.colorScheme.error)
                else -> {
                    val concepts = Vocabulary.conceptsForLabels(labels.filter { it.confidence >= 0.6f }.map { it.label })
                    if (concepts.isNotEmpty()) {
                        Text(L("Categorie"), style = MaterialTheme.typography.titleSmall)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            concepts.forEach { SuggestionChip(onClick = {}, label = { Text("${it.emoji} ${it.name}") }) }
                        }
                        Spacer(Modifier.height(8.dp))
                    }
                    Text(L("Cosa ho riconosciuto"), style = MaterialTheme.typography.titleSmall)
                    if (labels.isEmpty()) Text(L("Niente di specifico."), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        labels.forEach {
                            SuggestionChip(onClick = {}, label = { Text("${Vocabulary.localizedLabel(it.label)} ${(it.confidence * 100).toInt()}%") })
                        }
                    }
                    Text(
                        L("Presto potrai correggere le etichette con un tocco."),
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.outline,
                    )
                }
            }
            if (!m.isVideo) {
                HorizontalDivider(Modifier.padding(vertical = 12.dp))
                QualityBenchEditor(m.id, labels)
            }
        }
    }
    chosenFace?.let { f ->
        FaceDialog(vm, f, m, onDismiss = { chosenFace = null }, onChanged = { chosenFace = null; facesVersion++ }, onPerson = onPerson)
    }
}

private fun FaceWithPerson.thumb(m: MediaEntity) = FaceThumb(m.id, m.isVideo, m.dateModified, frameMs, boxLeft, boxTop, boxRight, boxBottom)

/** Cosa fare con un volto: dargli un nome, correggerlo o vedere tutte le foto della persona. */
@Composable
private fun FaceDialog(vm: GalleryViewModel, f: FaceWithPerson, m: MediaEntity, onDismiss: () -> Unit, onChanged: () -> Unit, onPerson: (Long) -> Unit) {
    var naming by remember { mutableStateOf(false) }
    val named by produceState(emptyList<PersonName>(), naming) { value = vm.namedPeople() }
    val who = f.personName
    if (naming) {
        NameDialog(
            initial = null,
            title = if (who == null) L("Come si chiama?") else L("Chi è, allora?"),
            existing = named,
            onDismiss = onDismiss,
        ) { name -> vm.nameFace(f.id, name) { onChanged() } }
        return
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        icon = { FaceCircle(f.thumb(m), 72) },
        title = { Text(who ?: L("Persona senza nome")) },
        text = {
            Column {
                if (who == null) {
                    TextButton(onClick = { naming = true }) { Text(L("Dai un nome (vale per tutte le sue foto)")) }
                } else {
                    TextButton(onClick = { vm.removeFace(f.id); onChanged() }) { Text(L("Non è %s", who)) }
                    TextButton(onClick = { naming = true }) { Text(L("È un'altra persona…")) }
                }
                f.personId?.let { pid ->
                    TextButton(onClick = { onDismiss(); onPerson(pid) }) { Text(if (who == null) L("Vedi tutte le sue foto") else L("Vedi tutte le foto di %s", who)) }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(L("Chiudi")) } },
    )
}

@Composable
private fun InfoLine(label: String, value: String) {
    Row(Modifier.padding(vertical = 3.dp)) {
        Text(label, Modifier.width(110.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, Modifier.weight(1f))
    }
}

/** Etichettatura a mano per il banco qualità (misura la precisione del riconoscimento). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun QualityBenchEditor(mediaId: Long, labels: List<MediaLabelEntity>) {
    val ctx = LocalContext.current
    val store = (ctx.applicationContext as StafirApp).container.quality
    val samples by store.samples.collectAsStateWithLifecycle()
    val saved = samples.firstOrNull { it.mediaId == mediaId }?.expected
    var open by remember(mediaId) { mutableStateOf(false) }
    var chosen by remember(mediaId, saved) { mutableStateOf(saved ?: emptySet()) }

    if (!open) {
        TextButton(onClick = { open = true }) {
            Text(if (saved != null) L("Banco qualità: modifica le etichette di questa foto") else L("Banco qualità: aggiungi questa foto"))
        }
        return
    }
    Text(L("Banco qualità"), style = MaterialTheme.typography.titleSmall)
    Text(
        L("Seleziona TUTTE le categorie presenti nella foto. Servono a misurare quanto è preciso il riconoscimento (Impostazioni → Avanzate)."),
        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Vocabulary.concepts.forEach { c ->
            FilterChip(
                selected = c.id in chosen,
                onClick = { chosen = if (c.id in chosen) chosen - c.id else chosen + c.id },
                label = { Text("${c.emoji} ${c.name}") },
            )
        }
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Button(onClick = { store.put(mediaId, chosen); open = false }) { Text(L("Salva")) }
        TextButton(onClick = {
            chosen = Vocabulary.conceptsForLabels(labels.filter { it.confidence >= 0.6f }.map { it.label }).map { it.id }.toSet()
        }) { Text(L("Parti dal riconoscimento")) }
        if (saved != null) TextButton(onClick = { store.remove(mediaId); open = false }) { Text(L("Togli")) }
    }
}
