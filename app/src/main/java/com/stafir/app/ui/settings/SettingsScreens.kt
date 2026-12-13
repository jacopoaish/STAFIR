package com.stafir.app.ui.settings

import com.stafir.domain.L

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.BatteryChargingFull
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Face
import androidx.compose.material.icons.filled.Landscape
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.filled.PermMedia
import androidx.compose.material.icons.filled.Place
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.filled.Science
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stafir.ai.FaceRecognizer
import com.stafir.app.BuildConfigInfo
import com.stafir.app.StafirApp
import com.stafir.app.indexing.AnalysisPipeline
import com.stafir.app.system.DeviceHelper
import com.stafir.app.ui.GalleryViewModel
import com.stafir.app.ui.common.Format
import com.stafir.app.ui.onboarding.ToggleRow
import com.stafir.core.db.MediaEntity
import com.stafir.core.db.ValueCount
import com.stafir.domain.Source
import com.stafir.domain.Vocabulary
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Page(title: String, onBack: () -> Unit, content: @Composable () -> Unit) {
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(title) },
                navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, L("Indietro")) } },
            )
        },
    ) { p ->
        Column(Modifier.padding(p).fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
            content()
            Spacer(Modifier.height(32.dp))
        }
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(
        text, style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.primary,
        modifier = Modifier.padding(top = 20.dp, bottom = 4.dp),
    )
}

@Composable
private fun NavRow(icon: ImageVector, title: String, subtitle: String, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = MaterialTheme.colorScheme.primary)
        Spacer(Modifier.width(16.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null)
    }
}

/** Ricontrolla lo stato dei permessi quando si torna dalle impostazioni di sistema. */
@Composable
private fun rememberResumeTick(): Int {
    var tick by remember { mutableIntStateOf(0) }
    val owner = LocalLifecycleOwner.current
    DisposableEffect(owner) {
        val obs = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_RESUME) tick++ }
        owner.lifecycle.addObserver(obs)
        onDispose { owner.lifecycle.removeObserver(obs) }
    }
    return tick
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(
    vm: GalleryViewModel,
    onBack: () -> Unit,
    onStats: () -> Unit,
    onBatteryGuide: () -> Unit,
    onQuality: () -> Unit,
) {
    val ctx = LocalContext.current
    val app = ctx.applicationContext as StafirApp
    val settings = vm.settings
    val s by settings.values.collectAsStateWithLifecycle()
    val tick = rememberResumeTick()
    var advanced by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    var message by remember { mutableStateOf<String?>(null) }

    Page(L("Impostazioni"), onBack) {
        SectionTitle(L("Riconoscimento"))
        ToggleRow(Icons.Filled.Landscape, L("Scene e oggetti"), L("Mare, montagna, cibo, animali, documenti…"), s.recognizeScenes) { settings.setRecognizeScenes(it) }
        ToggleRow(Icons.Filled.Place, L("Luoghi"), L("Città, regione e paese dal GPS, senza internet"), s.recognizePlaces) { settings.setRecognizePlaces(it) }
        ToggleRow(Icons.Filled.Videocam, L("Video"), L("3 fotogrammi chiave per ogni video"), s.recognizeVideos) { settings.setRecognizeVideos(it) }
        ToggleRow(Icons.Filled.Face, L("Volti e persone"), L("Raggruppa le foto della stessa persona, solo sul telefono"), s.recognizeFaces) {
            settings.setRecognizeFaces(it)
            app.container.scheduler.scheduleAnalysis(now = false)
        }
        ToggleRow(Icons.Filled.Description, L("Testo, scontrini e documenti"), L("Legge le scritte nelle foto di documenti e negli screenshot, senza internet"), s.recognizeText) {
            settings.setRecognizeText(it)
            app.container.scheduler.scheduleAnalysis(now = false)
        }
        ToggleRow(Icons.Filled.BatteryChargingFull, L("Solo in carica"), L("Consigliato: l'analisi automatica parte quando il telefono è in carica"), s.onlyWhileCharging) {
            settings.setOnlyWhileCharging(it)
            app.container.scheduler.scheduleAnalysis(now = false)
        }
        Row {
            Button(onClick = { vm.analyzeNow() }) { Text(L("Analizza ora")) }
            Spacer(Modifier.width(8.dp))
            OutlinedButton(onClick = { vm.stopAnalysis() }) { Text(L("Ferma")) }
        }
        NavRow(Icons.Filled.BarChart, L("Archivio e avanzamento"), L("Quanti file, quanto spazio, cosa è stato riconosciuto"), onStats)

        SectionTitle(L("Funzionamento in background"))
        NavRow(
            Icons.Filled.BatteryChargingFull,
            if (DeviceHelper.isXiaomi) L("Avvio automatico e batteria (HyperOS)") else L("Batteria"),
            if (tick >= 0 && DeviceHelper.isIgnoringBatteryOptimizations(ctx)) L("Nessuna restrizione: ottimo") else L("Da configurare: tocca qui"),
            onBatteryGuide,
        )
        if (DeviceHelper.supportsManageMedia) {
            val can = tick >= 0 && DeviceHelper.canManageMedia(ctx)
            NavRow(
                Icons.Filled.PermMedia,
                L("Gestione contenuti multimediali"),
                if (can) L("Attiva: cestino e preferiti senza conferme ripetute") else L("Facoltativo: evita una conferma per ogni file spostato nel cestino"),
            ) { DeviceHelper.launchFirst(ctx, listOf(DeviceHelper.manageMediaIntent(ctx))) }
        }

        SectionTitle(L("Aspetto"))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Palette, null, tint = MaterialTheme.colorScheme.primary)
            Spacer(Modifier.width(16.dp))
            SingleChoiceSegmentedButtonRow {
                listOf(L("Sistema"), L("Chiaro"), L("Scuro")).forEachIndexed { i, label ->
                    SegmentedButton(
                        selected = s.themeMode == i,
                        onClick = { settings.setThemeMode(i) },
                        shape = SegmentedButtonDefaults.itemShape(i, 3),
                    ) { Text(label) }
                }
            }
        }

        SectionTitle(L("Lingua"))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Language, null, tint = MaterialTheme.colorScheme.primary)
            Spacer(Modifier.width(16.dp))
            val codes = listOf("auto", "it", "en")
            SingleChoiceSegmentedButtonRow {
                listOf(L("Automatica"), "Italiano", "English").forEachIndexed { i, label ->
                    SegmentedButton(
                        selected = settings.language == codes[i],
                        onClick = {
                            if (settings.language != codes[i]) {
                                settings.setLanguage(codes[i], ctx)
                                (ctx as? android.app.Activity)?.recreate()
                            }
                        },
                        shape = SegmentedButtonDefaults.itemShape(i, 3),
                    ) { Text(label) }
                }
            }
        }

        SectionTitle(L("Privacy"))
        Row(Modifier.padding(vertical = 8.dp)) {
            Icon(Icons.Filled.Lock, null, tint = MaterialTheme.colorScheme.primary)
            Spacer(Modifier.width(16.dp))
            Text(
                L("Stafir non ha il permesso di accedere a internet: foto, video e risultati del riconoscimento restano sul telefono. ") +
                    L("I file non vengono mai copiati, spostati o cancellati senza una tua conferma."),
                style = MaterialTheme.typography.bodyMedium,
            )
        }

        HorizontalDivider(Modifier.padding(top = 16.dp))
        Row(
            Modifier.fillMaxWidth().clickable { advanced = !advanced }.padding(vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Filled.Tune, null, tint = MaterialTheme.colorScheme.primary)
            Spacer(Modifier.width(16.dp))
            Text(L("Avanzate"), style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
            Icon(if (advanced) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null)
        }
        if (advanced) {
            Text(L("Soglia di riconoscimento: %s%", (s.minConfidence * 100).toInt()), style = MaterialTheme.typography.titleSmall)
            Text(
                L("Più bassa = più risultati ma meno precisi. Più alta = meno risultati ma più sicuri."),
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Slider(value = s.minConfidence, onValueChange = { settings.setMinConfidence((it * 20).toInt() / 20f) }, valueRange = 0.4f..0.9f, steps = 9)

            NavRow(
                Icons.Filled.Science,
                L("Banco qualità"),
                L("Misura precisione e velocità del riconoscimento sulle tue foto etichettate a mano"),
                onQuality,
            )

            SectionTitle(L("Modelli in uso"))
            ModelRow(L("Scene e oggetti"), L("Google ML Kit Image Labeling (incluso, 400+ categorie)"), L("CPU · TFLite/XNNPACK"))
            ModelRow(
                L("Volti"),
                L("Google ML Kit Face Detection + FaceNet 128-d (Apache 2.0, incluso)"),
                if (FaceRecognizer.modelPresent(app)) L("CPU · TFLite/XNNPACK, 4 thread") else L("Modello non presente in questa build"),
            )
            ModelRow(L("Testo e scontrini"), L("Google ML Kit Text Recognition, alfabeto latino (incluso)"), L("CPU · solo foto con testo e screenshot"))
            ModelRow(L("Selfie"), L("Etichetta «selfie» + un volto grande e vicino (dai volti già trovati)"), L("Nessun calcolo in più"))
            ModelRow(L("Luoghi"), L("GeoNames città >15.000 abitanti (incluso)"), if (app.container.geocoder.isAvailable) L("Pronto") else L("Dati non presenti in questa build"))
            ModelRow(L("Comprensione frasi"), L("Analizzatore italiano e inglese a regole, riconosce anche i nomi delle persone"), L("< 1 ms per frase"))
            Text(
                L("In arrivo: CLIP multilingue su NPU Hexagon per la ricerca per immagini, e piccolo modello linguistico locale. ") +
                    L("Il «banco di prova» per confrontarli arriverà con le funzioni avanzate."),
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )

            SectionTitle(L("Manutenzione"))
            Row {
                OutlinedButton(onClick = {
                    scope.launch {
                        withContext(Dispatchers.IO) { app.container.database.mediaDao().retryFailed() }
                        vm.analyzeNow(); message = L("Riprovo i file saltati.")
                    }
                }) { Text(L("Riprova saltati")) }
                Spacer(Modifier.width(8.dp))
                OutlinedButton(onClick = {
                    scope.launch {
                        withContext(Dispatchers.IO) { app.container.database.mediaDao().resetAllAnalysis() }
                        message = L("Rianalizzerò tutto l'archivio (in carica).")
                    }
                }) { Text(L("Rianalizza tutto")) }
            }
            OutlinedButton(onClick = {
                app.container.mediaSync.forceFullSyncNextTime()
                app.requestSync(0)
                message = L("Ricostruisco l'indice dei file.")
            }) { Text(L("Ricostruisci indice file")) }
            message?.let { Text(it, color = MaterialTheme.colorScheme.primary) }

            SectionTitle(L("Informazioni"))
            Text(L("Stafir %s · analisi v%s", BuildConfigInfo.versionName(ctx), AnalysisPipeline.VERSION), style = MaterialTheme.typography.bodySmall)
            Text(L("Dispositivo: %s", DeviceHelper.deviceName), style = MaterialTheme.typography.bodySmall)
            Text(
                L("Icona: immagine scelta dall'autore dell'app."),
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun ModelRow(title: String, model: String, hw: String) {
    Column(Modifier.padding(vertical = 6.dp)) {
        Text(title, style = MaterialTheme.typography.titleSmall)
        Text(model, style = MaterialTheme.typography.bodyMedium)
        Text(hw, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun StatsScreen(vm: GalleryViewModel, onBack: () -> Unit) {
    val kinds by vm.kindStats.collectAsStateWithLifecycle()
    val a by vm.analysis.collectAsStateWithLifecycle()
    val ctx = LocalContext.current
    val dao = (ctx.applicationContext as StafirApp).container.database.mediaDao()
    val failed by dao.failed().collectAsStateWithLifecycle(initialValue = emptyList<MediaEntity>())
    val sources by dao.sourceStats().collectAsStateWithLifecycle(initialValue = emptyList<ValueCount>())
    val labels by produceState(emptyList<ValueCount>(), a.analyzed / 200) {
        value = withContext(Dispatchers.IO) { dao.topLabels(30) }
    }

    Page(L("Archivio"), onBack) {
        val photos = kinds.firstOrNull { !it.isVideo }
        val videos = kinds.firstOrNull { it.isVideo }
        Card(Modifier.fillMaxWidth().padding(top = 8.dp)) {
            Column(Modifier.padding(16.dp)) {
                Text(L("%s elementi", Format.count((photos?.count ?: 0) + (videos?.count ?: 0))), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
                Text(L("%s foto · %s", Format.count(photos?.count ?: 0), Format.bytes(photos?.bytes ?: 0)))
                Text(L("%s video · %s", Format.count(videos?.count ?: 0), Format.bytes(videos?.bytes ?: 0)))
                Text(
                    L("Spazio usato da Stafir: %s (solo indice, nessuna copia dei file)", Format.bytes(ctx.getDatabasePath("stafir.db").length())),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        SectionTitle(L("Riconoscimento"))
        LinearProgressIndicator(
            progress = { if (a.total > 0) (a.analyzed + a.failed).toFloat() / a.total else 0f },
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(6.dp))
        Text(L("Analizzati: %s · Da fare: %s · Saltati: %s", Format.count(a.analyzed), Format.count(a.pending), Format.count(a.failed)))
        Text(
            when {
                a.running -> L("In corso · tempo stimato: %s", Format.eta(a.etaSeconds))
                a.waitingForCharge -> L("In attesa della ricarica · tempo stimato: %s", Format.eta(a.etaSeconds))
                a.pending == 0 -> L("Tutto l'archivio è stato analizzato ✓")
                else -> L("In pausa")
            },
            style = MaterialTheme.typography.bodySmall,
        )

        SectionTitle(L("Provenienza"))
        sources.forEach {
            Text("${runCatching { Source.valueOf(it.value).localized }.getOrDefault(it.value)}: ${Format.count(it.count)}")
        }

        if (labels.isNotEmpty()) {
            SectionTitle(L("Cosa c'è nel tuo archivio"))
            Text(labels.joinToString(" · ") { "${Vocabulary.localizedLabel(it.value)} (${Format.count(it.count)})" }, style = MaterialTheme.typography.bodyMedium)
        }

        if (failed.isNotEmpty()) {
            SectionTitle(L("File saltati (%s)", failed.size))
            Text(L("Questi file non sono stati analizzati. Di solito sono danneggiati o in un formato particolare: restano comunque visibili nella galleria."), style = MaterialTheme.typography.bodySmall)
            failed.take(100).forEach {
                Column(Modifier.padding(vertical = 4.dp)) {
                    Text(it.displayName, style = MaterialTheme.typography.bodyMedium)
                    Text("${it.relativePath} · ${it.analysisError ?: ""}", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
                }
            }
        }
    }
}

@Composable
fun BatteryGuideScreen(vm: GalleryViewModel, onBack: () -> Unit) {
    val ctx = LocalContext.current
    val tick = rememberResumeTick()
    val s by vm.settings.values.collectAsStateWithLifecycle()
    val batteryOk = tick >= 0 && DeviceHelper.isIgnoringBatteryOptimizations(ctx)

    Page(if (DeviceHelper.isXiaomi) L("HyperOS: non fermare l'analisi") else L("Batteria"), onBack) {
        Text(
            L("Il riconoscimento lavora in background. %s a volte chiude le app per risparmiare batteria: ", if (DeviceHelper.isXiaomi) L("HyperOS") else L("Il sistema")) +
                L("segui questi passi una volta sola."),
            style = MaterialTheme.typography.bodyLarge, modifier = Modifier.padding(vertical = 8.dp),
        )
        if (DeviceHelper.isXiaomi) {
            GuideStep(
                1, L("Attiva «Avvio automatico»"),
                L("Si apre la schermata di HyperOS: cerca Stafir nell'elenco e attiva l'interruttore. Poi torna qui e tocca «Fatto»."),
                done = s.autostartConfirmed,
                action = L("Apri") to { DeviceHelper.launchFirst(ctx, DeviceHelper.autostartIntents(ctx)); Unit },
                secondary = (if (s.autostartConfirmed) L("Annulla") else L("Fatto")) to { vm.settings.setAutostartConfirmed(!s.autostartConfirmed); Unit },
            )
        }
        GuideStep(
            if (DeviceHelper.isXiaomi) 2 else 1, L("Batteria: «Nessuna restrizione»"),
            if (DeviceHelper.isXiaomi) L("Nella schermata Risparmio batteria scegli «Nessuna restrizione». Se compare una richiesta di sistema, tocca «Consenti».")
            else L("Consenti all'app di funzionare in background senza ottimizzazioni."),
            done = batteryOk,
            action = L("Apri") to {
                if (DeviceHelper.isXiaomi) DeviceHelper.launchFirst(ctx, DeviceHelper.xiaomiBatteryIntents(ctx))
                else DeviceHelper.launchFirst(ctx, listOf(DeviceHelper.batteryOptimizationIntent(ctx)))
                Unit
            },
            secondary = if (DeviceHelper.isXiaomi && !batteryOk) L("Richiesta di sistema") to { DeviceHelper.launchFirst(ctx, listOf(DeviceHelper.batteryOptimizationIntent(ctx))); Unit } else null,
        )
        if (DeviceHelper.isXiaomi) {
            GuideStep(
                3, L("Blocca Stafir nelle app recenti (facoltativo)"),
                L("Apri le app recenti, tieni premuta l'anteprima di Stafir e tocca il lucchetto 🔒. Così HyperOS non la chiude pulendo la memoria."),
                done = false, action = null, secondary = null,
            )
        }
        Spacer(Modifier.height(16.dp))
        Text(
            L("Puoi verificare che funzioni: metti il telefono in carica con lo schermo spento e, dopo qualche minuto, il numero di file analizzati deve crescere."),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun GuideStep(
    n: Int,
    title: String,
    text: String,
    done: Boolean,
    action: Pair<String, () -> Unit>?,
    secondary: Pair<String, () -> Unit>?,
) {
    Card(
        Modifier.fillMaxWidth().padding(vertical = 6.dp),
        colors = CardDefaults.cardColors(
            containerColor = if (done) MaterialTheme.colorScheme.secondaryContainer else MaterialTheme.colorScheme.surfaceContainerHigh,
        ),
    ) {
        Column(Modifier.padding(16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    if (done) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked, null,
                    tint = if (done) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline,
                    modifier = Modifier.size(22.dp),
                )
                Spacer(Modifier.width(10.dp))
                Text("$n. $title", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            }
            Spacer(Modifier.height(6.dp))
            Text(text, style = MaterialTheme.typography.bodyMedium)
            Row {
                action?.let { (label, f) -> TextButton(onClick = f) { Text(label) } }
                secondary?.let { (label, f) -> TextButton(onClick = f) { Text(label) } }
            }
        }
    }
}
