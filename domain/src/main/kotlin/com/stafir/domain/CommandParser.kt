package com.stafir.domain

/** Le azioni che Stafir sa eseguire da una frase. */
enum class Action(val italian: String) {
    CREATE_ALBUM("Crea l'album"),
    ADD_TO_ALBUM("Aggiungi all'album"),
    MOVE_TO_FOLDER("Sposta nella cartella"),
    TRASH("Sposta nel cestino"),
    SHARE("Condividi"),
    FAVORITE("Aggiungi ai preferiti"),
    UNFAVORITE("Togli dai preferiti"),
}

/**
 * Un comando eseguibile: cosa fare ([action]), eventualmente su quale album o cartella ([target]),
 * e a quali file: [query] è la parte della frase che descrive i file, da passare alla ricerca.
 */
data class ActionCommand(val action: Action, val target: String?, val query: String) {
    /** Es. «Crea l'album «Canada»». */
    val title: String get() = if (target != null) "${L(action.italian)} «$target»" else L(action.italian)
}

/**
 * Riconosce i comandi nelle frasi in italiano, per esempio:
 * «crea un album Canada con le foto in Canada», «metti le foto di Marco nell'album Famiglia»,
 * «sposta gli screenshot nella cartella Archivio», «elimina gli screenshot del 2021»,
 * «condividi le foto del mare di agosto», «aggiungi ai preferiti i selfie in Colombia».
 */
object CommandParser {

    // Italiano e inglese
    private val CREATE = setOf("crea", "creami", "fai", "fammi", "componi", "nuovo", "prepara",
        "create", "make", "new", "build", "start")
    private val PUT = setOf("aggiungi", "metti", "inserisci", "sposta", "spostami", "salva",
        "add", "put", "move", "insert", "save", "place")
    private val TRASH_VERBS = setOf("elimina", "cancella", "cestina", "butta", "rimuovi",
        "delete", "trash", "erase", "bin", "remove")
    private val SHARE_VERBS = setOf("condividi", "manda", "invia", "inviami", "mandami", "share", "send")
    private val REMOVE_VERBS = setOf("togli", "leva", "rimuovi", "remove", "take")
    private val FAVORITE_VERBS = setOf("favorite", "favourite", "star", "heart")
    private val UNFAVORITE_VERBS = setOf("unfavorite", "unfavourite", "unstar")
    private val POLITE = setOf("per", "favore", "puoi", "potresti", "mi", "ora", "adesso", "dai",
        "please", "can", "could", "would", "you", "now", "just", "pls")

    /** Parole dopo cui finisce il nome dell'album o della cartella. */
    private val NAME_END = setOf("con", "che", "usando", "contenente", "dove", "per", "e", "mettendo", "mettendoci", "dentro",
        "with", "containing", "using", "of", "from", "that", "where", "and", "for", "including")
    /** Parole che precedono il nome e non ne fanno parte («album chiamato Mare»). */
    private val NAME_INTRO = setOf("chiamato", "chiamata", "nominato", "nominata", "intitolato", "intitolata", "di", "nome", "dal", "col", "il",
        "called", "named", "titled", "the")

    private val FAVORITES = Regex("""\b(?:(?:a|ai|nei|tra|fra|dai|dei|nelle|alle|dalle|in|to|from|into|as|among)\s+(?:i\s+|le\s+|my\s+|the\s+|a\s+)?)?(?:preferiti|preferite|preferito|preferita|favorites|favourites|favorite|favourite)\b""", RegexOption.IGNORE_CASE)

    private data class Word(val text: String, val lower: String, val start: Int, val end: Int)

    fun parse(text: String): ActionCommand? {
        val words = Regex("""[\p{L}\p{N}]+|«[^»]*»|"[^"]*"|“[^”]*”""").findAll(text).map {
            Word(it.value, it.value.lowercase(), it.range.first, it.range.last + 1)
        }.toList()
        if (words.isEmpty()) return null
        // il verbo è tra le prime parole (dopo eventuali «per favore», «puoi»…)
        var v = 0
        while (v < words.size && v < 3 && words[v].lower in POLITE) v++
        if (v >= words.size) return null
        val verb = words[v].lower
        val afterVerb = v + 1

        val albumAt = words.indexOfFirst { it.lower == "album" }
        val folderAt = words.indexOfFirst { it.lower == "cartella" || it.lower == "folder" }
        val hasFavorites = FAVORITES.containsMatchIn(text)

        fun named(at: Int): Pair<String?, Int> = nameAfter(words, at)

        return when {
            // «crea un album …» / «nuovo album …»
            verb in CREATE && albumAt >= 0 -> {
                val (name, end) = named(albumAt)
                val query = remove(text, words, listOf(0 until afterVerb, albumAt until end))
                ActionCommand(Action.CREATE_ALBUM, name, query.ifBlank { "" })
            }
            // «metti … nell'album …»
            (verb in PUT) && albumAt >= 0 -> {
                val (name, end) = named(albumAt)
                ActionCommand(Action.ADD_TO_ALBUM, name, remove(text, words, listOf(0 until afterVerb, albumAt until end)))
            }
            // «sposta … nella cartella …»
            (verb in PUT) && folderAt >= 0 -> {
                val (name, end) = named(folderAt)
                ActionCommand(Action.MOVE_TO_FOLDER, name, remove(text, words, listOf(0 until afterVerb, folderAt until end)))
            }
            verb in UNFAVORITE_VERBS ->
                ActionCommand(Action.UNFAVORITE, null, removeFavorites(remove(text, words, listOf(0 until afterVerb))))
            verb in FAVORITE_VERBS && !hasFavorites ->
                ActionCommand(Action.FAVORITE, null, remove(text, words, listOf(0 until afterVerb)))
            // «togli dai preferiti …»
            verb in REMOVE_VERBS && hasFavorites ->
                ActionCommand(Action.UNFAVORITE, null, removeFavorites(remove(text, words, listOf(0 until afterVerb))))
            // «aggiungi ai preferiti …» / «metti tra i preferiti …»
            (verb in PUT || verb in FAVORITE_VERBS) && hasFavorites ->
                ActionCommand(Action.FAVORITE, null, removeFavorites(remove(text, words, listOf(0 until afterVerb))))
            verb in TRASH_VERBS || (verb in PUT && words.any { it.lower in setOf("cestino", "trash", "bin") }) ->
                ActionCommand(Action.TRASH, null, remove(text, words, listOf(0 until afterVerb)).removeTrashWords())
            verb in SHARE_VERBS ->
                ActionCommand(Action.SHARE, null, remove(text, words, listOf(0 until afterVerb)))
            else -> null
        }
    }

    /** Il nome dopo «album»/«cartella» e l'indice della prima parola che non ne fa parte. */
    private fun nameAfter(words: List<Word>, at: Int): Pair<String?, Int> {
        var i = at + 1
        while (i < words.size && words[i].lower in NAME_INTRO && !isQuoted(words[i].text)) i++
        if (i < words.size && isQuoted(words[i].text)) {
            val name = words[i].text.drop(1).dropLast(1).trim()
            return (name.ifBlank { null }) to i + 1
        }
        val start = i
        while (i < words.size && words[i].lower !in NAME_END) i++
        if (i == start) return null to start
        val name = words.subList(start, i).joinToString(" ") { it.text }
        return capitalize(name) to i
    }

    private fun isQuoted(s: String) = s.length >= 2 && (s[0] == '«' || s[0] == '"' || s[0] == '“')

    private fun capitalize(s: String) = s.replaceFirstChar { if (it.isLowerCase()) it.titlecase() else it.toString() }

    /** Il testo senza le parole indicate (verbo, «album Nome»…), con gli spazi sistemati. */
    private fun remove(text: String, words: List<Word>, ranges: List<IntRange>): String {
        val cut = ranges.filter { !it.isEmpty() }.map { r -> words[r.first].start until words[r.last].end }.sortedBy { it.first }
        val sb = StringBuilder()
        var from = 0
        for (c in cut) {
            if (c.first > from) sb.append(text, from, c.first)
            sb.append(' ')
            from = maxOf(from, c.last + 1)
        }
        if (from < text.length) sb.append(text, from, text.length)
        return trimFiller(sb.toString())
    }

    private val LEAD_FILLER = setOf("un", "uno", "una", "l", "il", "lo", "la", "nuovo", "nuova", "con", "che", "contenente", "usando", "dentro", "mettendo", "mettendoci", "e", "tutte", "tutti",
        "a", "an", "the", "new", "with", "containing", "using", "and", "all", "of", "my", "out")
    private val TRAIL_FILLER = setOf("nell", "nella", "nel", "nello", "nei", "nelle", "in", "all", "alla", "al", "allo", "ai", "alle", "a", "dentro", "l", "un", "una", "e",
        "into", "to", "the", "an", "and", "my", "as", "from", "out", "of")

    /** Toglie le parolette rimaste all'inizio e alla fine («un … con», «… nell'»). */
    private fun trimFiller(s: String): String {
        var t = s.replace(Regex("""\s+"""), " ").trim()
        while (true) {
            val first = Regex("""^([\p{L}]+)'?\s*""").find(t) ?: break
            if (first.groupValues[1].lowercase() !in LEAD_FILLER || first.value.length >= t.length) break
            t = t.substring(first.value.length)
        }
        while (true) {
            val last = Regex("""\s*\b([\p{L}]+)'?$""").find(t) ?: break
            if (last.groupValues[1].lowercase() !in TRAIL_FILLER) break
            t = t.substring(0, last.range.first).trim()
        }
        return t.trim()
    }

    private fun removeFavorites(s: String) = trimFiller(FAVORITES.replace(s, " "))

    private fun String.removeTrashWords() =
        trimFiller(replace(Regex("""\b(?:nel|nella|in|al|to|into)\s+(?:the\s+)?(?:cestino|trash|bin|recycle bin)\b""", RegexOption.IGNORE_CASE), " "))
}
