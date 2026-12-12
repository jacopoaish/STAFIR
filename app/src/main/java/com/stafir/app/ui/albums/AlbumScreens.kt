package com.stafir.app.ui.albums

import com.stafir.domain.L

import android.content.Intent
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.RemoveCircleOutline
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.paging.compose.collectAsLazyPagingItems
import androidx.paging.compose.itemKey
import coil3.compose.AsyncImage
import com.stafir.app.ui.GalleryViewModel
import com.stafir.app.ui.common.Format
import com.stafir.app.ui.common.Thumb
import com.stafir.core.media.MediaStoreSync

/** Elenco degli album di Stafir. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AlbumsScreen(vm: GalleryViewModel, onBack: () -> Unit, onAlbum: (Long) -> Unit) {
    val albums by vm.albums.collectAsStateWithLifecycle()
    var creating by remember { mutableStateOf(false) }

    Scaffold(topBar = {
        TopAppBar(
            title = { Text(L("Album")) },
            navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L("Indietro")) } },
            actions = { IconButton(onClick = { creating = true }) { Icon(Icons.Filled.Add, L("Nuovo album")) } },
        )
    }) { p ->
        if (albums.isEmpty()) {
            Column(Modifier.padding(p).fillMaxSize().padding(24.dp), verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally) {
                Icon(Icons.Filled.PhotoLibrary, null, Modifier.size(56.dp), tint = MaterialTheme.colorScheme.primary)
                Spacer(Modifier.size(12.dp))
                Text(L("Nessun album, per ora"), style = MaterialTheme.typography.titleMedium)
                Spacer(Modifier.size(8.dp))
                Text(
                    L("Scrivi nella barra di ricerca, per esempio «crea un album Canada con le foto in Canada», ") +
                        L("oppure seleziona dei file nella griglia e tocca «Aggiungi a un album»."),
                    style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Spacer(Modifier.size(16.dp))
                Button(onClick = { creating = true }) { Text(L("Crea un album")) }
            }
        } else {
            LazyVerticalGrid(
                columns = GridCells.Fixed(2),
                modifier = Modifier.padding(p).fillMaxSize(),
                contentPadding = PaddingValues(12.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                items(albums, key = { it.id }) { a ->
                    Column(Modifier.clickable { onAlbum(a.id) }) {
                        Box(
                            Modifier.aspectRatio(1f).clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.surfaceContainerHigh),
                            contentAlignment = Alignment.Center,
                        ) {
                            val cover = a.coverId
                            if (cover != null) {
                                AsyncImage(Thumb(cover, a.coverIsVideo == true, a.coverDateModified ?: 0), a.name, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                            } else {
                                Icon(Icons.Filled.PhotoLibrary, null, Modifier.size(40.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                        Text(a.name, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 6.dp))
                        Text(Format.plural(a.count, "file", "file"), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
        }
    }
    if (creating) {
        AlbumNameDialog(title = L("Nuovo album"), initial = "", confirm = L("Crea"), onDismiss = { creating = false }) { name ->
            creating = false
            vm.createAlbum(name) { onAlbum(it) }
        }
    }
}

/** Le foto e i video di un album: tieni premuto per selezionare e togliere dall'album. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
fun AlbumScreen(vm: GalleryViewModel, albumId: Long, onBack: () -> Unit, onOpen: (Int) -> Unit) {
    val ctx = LocalContext.current
    val album by remember(albumId) { vm.album(albumId) }.collectAsStateWithLifecycle(initialValue = null)
    val items = remember(albumId) { vm.albumPaging(albumId) }.collectAsLazyPagingItems()
    var selected by remember { mutableStateOf<Map<Long, Boolean>>(emptyMap()) } // id -> è un video
    var menu by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf(false) }
    val selecting = selected.isNotEmpty()
    BackHandler(enabled = selecting) { selected = emptyMap() }
    val name = album?.name ?: ""

    Scaffold(topBar = {
        if (selecting) {
            TopAppBar(
                title = { Text(Format.plural(selected.size, "selezionato", "selezionati")) },
                navigationIcon = { IconButton(onClick = { selected = emptyMap() }) { Icon(Icons.Filled.Close, L("Annulla")) } },
                actions = {
                    IconButton(onClick = {
                        val uris = ArrayList(selected.map { (id, video) -> MediaStoreSync.contentUri(id, video) })
                        val send = Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                            type = "*/*"
                            putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        ctx.startActivity(Intent.createChooser(send, L("Condividi")))
                    }) { Icon(Icons.Filled.Share, L("Condividi")) }
                    IconButton(onClick = {
                        val n = selected.size
                        vm.removeFromAlbum(albumId, selected.keys)
                        selected = emptyMap()
                        Toast.makeText(ctx, L("Tolti dall'album %s (restano nel telefono)", Format.plural(n, "file", "file")), Toast.LENGTH_LONG).show()
                    }) { Icon(Icons.Filled.RemoveCircleOutline, L("Togli dall'album")) }
                },
            )
        } else {
            TopAppBar(
                title = { Text(name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L("Indietro")) } },
                actions = {
                    Box {
                        IconButton(onClick = { menu = true }) { Icon(Icons.Filled.MoreVert, L("Altre azioni")) }
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            DropdownMenuItem(text = { Text(L("Rinomina l'album…")) }, onClick = { menu = false; renaming = true })
                            DropdownMenuItem(text = { Text(L("Elimina l'album…")) }, onClick = { menu = false; deleting = true })
                        }
                    }
                },
            )
        }
    }) { p ->
        LazyVerticalGrid(
            columns = GridCells.Fixed(4),
            modifier = Modifier.padding(p).fillMaxSize(),
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                Text(
                    if (items.itemCount == 0) L("L'album è vuoto. Nella griglia principale seleziona dei file e tocca «Aggiungi a un album», ") +
                        L("oppure scrivi «metti le foto del mare nell'album %s».", name)
                    else Format.plural(items.itemCount, "file", "file") + L(" · tieni premuto per selezionare. I file restano nelle loro cartelle."),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                )
            }
            items(count = items.itemCount, key = items.itemKey { it.id }) { index ->
                val m = items[index]
                val isSel = m != null && m.id in selected
                Box(
                    Modifier.aspectRatio(1f).background(MaterialTheme.colorScheme.surfaceContainer)
                        .combinedClickable(
                            onClick = {
                                if (m == null) return@combinedClickable
                                if (selecting) selected = if (isSel) selected - m.id else selected + (m.id to m.isVideo) else onOpen(index)
                            },
                            onLongClick = { if (m != null) selected = if (isSel) selected - m.id else selected + (m.id to m.isVideo) },
                        )
                        .then(if (isSel) Modifier.border(3.dp, MaterialTheme.colorScheme.primary) else Modifier),
                ) {
                    if (m != null) {
                        AsyncImage(Thumb(m.id, m.isVideo, m.dateModified), m.displayName, Modifier.fillMaxSize().padding(if (isSel) 6.dp else 0.dp), contentScale = ContentScale.Crop)
                        if (m.isVideo) Icon(Icons.Filled.PlayArrow, null, tint = Color.White, modifier = Modifier.align(Alignment.BottomEnd).padding(4.dp).size(16.dp))
                        if (isSel) Icon(Icons.Filled.CheckCircle, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.align(Alignment.TopStart).padding(4.dp).size(20.dp))
                    }
                }
            }
        }
    }

    if (renaming) {
        AlbumNameDialog(title = L("Rinomina l'album"), initial = name, confirm = L("Salva"), onDismiss = { renaming = false }) {
            renaming = false
            vm.renameAlbum(albumId, it)
        }
    }
    if (deleting) {
        AlertDialog(
            onDismissRequest = { deleting = false },
            title = { Text(L("Eliminare l'album «%s»?", name)) },
            text = { Text(L("Si elimina solo l'album: le foto e i video restano nel telefono.")) },
            confirmButton = { Button(onClick = { deleting = false; vm.deleteAlbum(albumId); onBack() }) { Text(L("Elimina l'album")) } },
            dismissButton = { TextButton(onClick = { deleting = false }) { Text(L("Annulla")) } },
        )
    }
}

@Composable
fun AlbumNameDialog(title: String, initial: String, confirm: String, onDismiss: () -> Unit, onSave: (String) -> Unit) {
    var text by remember { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            OutlinedTextField(value = text, onValueChange = { text = it }, label = { Text(L("Nome dell'album")) }, singleLine = true)
        },
        confirmButton = { Button(onClick = { onSave(text.trim()) }, enabled = text.isNotBlank()) { Text(confirm) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(L("Annulla")) } },
    )
}

/** Sceglie un album esistente o ne crea uno nuovo per i file selezionati. */
@Composable
fun AddToAlbumDialog(vm: GalleryViewModel, onDismiss: () -> Unit, onPick: (String) -> Unit) {
    val albums by vm.albums.collectAsStateWithLifecycle()
    var text by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(L("Aggiungi a un album")) },
        text = {
            Column {
                OutlinedTextField(value = text, onValueChange = { text = it }, label = { Text(L("Nuovo album")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                if (albums.isNotEmpty()) {
                    Text(L("Oppure scegli:"), style = MaterialTheme.typography.labelLarge, modifier = Modifier.padding(top = 12.dp, bottom = 4.dp))
                    LazyColumn(Modifier.heightIn(max = 260.dp)) {
                        items(albums, key = { it.id }) { a ->
                            Row(Modifier.fillMaxWidth().clickable { onPick(a.name) }.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Filled.PhotoLibrary, null, Modifier.size(20.dp))
                                Spacer(Modifier.width(12.dp))
                                Text(a.name, Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text(Format.count(a.count), style = MaterialTheme.typography.bodySmall)
                            }
                            HorizontalDivider()
                        }
                    }
                }
            }
        },
        confirmButton = { Button(onClick = { onPick(text.trim()) }, enabled = text.isNotBlank()) { Text(L("Crea e aggiungi")) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(L("Annulla")) } },
    )
}
