package com.stafir.domain

import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters

/** Riconosce espressioni di data in italiano a partire dalla parola [start]. */
internal object DateExpressions {

    val MONTHS = listOf(
        "gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno",
        "luglio", "agosto", "settembre", "ottobre", "novembre", "dicembre",
    )
    // Niente abbreviazioni ("mar", "set"...): si confondono con parole normali o con
    // parole a metà mentre si scrive (es. "mar" → "mare").
    private fun month(t: String): Int? = MONTHS.indexOf(t).takeIf { it >= 0 }?.plus(1)

    private fun year(t: String?): Int? = t?.toIntOrNull()?.takeIf { it in 1900..2100 && t.length == 4 }

    /** Ritorna l'intervallo trovato e quante parole ha consumato, oppure null. */
    fun match(tokens: List<String>, start: Int, today: LocalDate, zone: ZoneId): Pair<DateRange, Int>? {
        fun at(k: Int) = tokens.getOrNull(start + k)
        fun range(from: LocalDate, toExclusive: LocalDate, label: String) = DateRange(
            from.atStartOfDay(zone).toInstant().toEpochMilli(),
            toExclusive.atStartOfDay(zone).toInstant().toEpochMilli(),
            label,
        )
        val t0 = at(0) ?: return null
        val t1 = at(1)
        val t2 = at(2)

        when (t0) {
            "oggi" -> return range(today, today.plusDays(1), "oggi") to 1
            "ieri" -> return range(today.minusDays(1), today, "ieri") to 1
            "stamattina", "stasera", "stanotte" -> return range(today, today.plusDays(1), "oggi") to 1
        }

        // "questa settimana", "questo mese", "quest anno"
        if (t0 == "questa" && t1 == "settimana") {
            val monday = today.with(TemporalAdjusters.previousOrSame(java.time.DayOfWeek.MONDAY))
            return range(monday, today.plusDays(1), "questa settimana") to 2
        }
        if (t0 == "questo" && t1 == "mese") return range(today.withDayOfMonth(1), today.plusDays(1), "questo mese") to 2
        if ((t0 == "quest" || t0 == "questo") && t1 == "anno") return range(today.withDayOfYear(1), today.plusDays(1), "quest'anno") to 2
        if (t0 == "quest" && t1 == "estate") return season("estate", today.year, ::range)?.let { it to 2 }

        // "settimana scorsa", "scorsa settimana", "mese scorso", "anno scorso"
        val pairScorso = setOf(t0, t1)
        if ("scorsa" in pairScorso && "settimana" in pairScorso) {
            val monday = today.with(TemporalAdjusters.previousOrSame(java.time.DayOfWeek.MONDAY))
            return range(monday.minusWeeks(1), monday, "settimana scorsa") to 2
        }
        if ("scorso" in pairScorso && "mese" in pairScorso) {
            val first = today.withDayOfMonth(1)
            return range(first.minusMonths(1), first, "mese scorso") to 2
        }
        if ("scorso" in pairScorso && "anno" in pairScorso) {
            val first = today.withDayOfYear(1)
            return range(first.minusYears(1), first, "anno scorso") to 2
        }
        // «la scorsa estate» / «l'estate scorsa»: l'ultima già finita (a novembre è quella di quest'anno)
        val todayMs = today.atStartOfDay(zone).toInstant().toEpochMilli()
        fun lastEnded(s: String): DateRange? {
            val c = season(s, today.year, ::range) ?: return null
            return if (c.toMs <= todayMs) c else season(s, today.year - 1, ::range)
        }
        if ((t0 == "scorsa" || t0 == "scorso") && t1 in SEASONS) return lastEnded(t1!!)?.let { it to 2 }
        if (t0 in SEASONS && (t1 == "scorsa" || t1 == "scorso")) return lastEnded(t0)?.let { it to 2 }

        // "ultimi 30 giorni", "ultime 2 settimane", "ultimo mese", "ultima settimana", "ultimo anno"
        if (t0 in setOf("ultimi", "ultime", "ultimo", "ultima", "negli")) {
            var k = 1
            if (t0 == "negli") { if (t1 != "ultimi") return null; k = 2 }
            val n = at(k)?.toIntOrNull()
            val unit = if (n != null) at(k + 1) else at(k)
            val count = n ?: 1
            val used = k + (if (n != null) 2 else 1)
            val from = when (unit) {
                "giorni", "giorno" -> today.minusDays(count.toLong() - 1)
                "settimane", "settimana" -> today.minusWeeks(count.toLong())
                "mesi", "mese" -> today.minusMonths(count.toLong())
                "anni", "anno" -> today.minusYears(count.toLong())
                else -> return null
            }
            return range(from, today.plusDays(1), "ultimi $count $unit") to used
        }

        // "dal 2020 al 2022"
        if ((t0 == "dal" || t0 == "da") && year(t1) != null && (t2 == "al" || t2 == "a") && year(at(3)) != null) {
            val y1 = year(t1)!!; val y2 = year(at(3))!!
            return range(LocalDate.of(minOf(y1, y2), 1, 1), LocalDate.of(maxOf(y1, y2) + 1, 1, 1), "$y1–$y2") to 4
        }

        // Stagioni: "estate 2023", "estate"
        if (t0 in SEASONS) {
            val y = year(t1)
            if (y != null) return season(t0, y, ::range)?.let { it to 2 }
            // senza anno: l'ultima stagione conclusa o in corso
            val candidate = season(t0, today.year, ::range)
            if (candidate != null) {
                val startOfThis = candidate.fromMs
                val todayMs = today.atStartOfDay(zone).toInstant().toEpochMilli()
                return (if (startOfThis <= todayMs) candidate else season(t0, today.year - 1, ::range)!!) to 1
            }
        }

        // Mese [anno]: "agosto 2023", "agosto"
        val m = month(t0)
        if (m != null) {
            val y = year(t1)
            if (y != null) {
                val from = LocalDate.of(y, m, 1)
                return range(from, from.plusMonths(1), "${MONTHS[m - 1]} $y") to 2
            }
            // senza anno: il mese più recente con quel nome
            val yy = if (m <= today.monthValue) today.year else today.year - 1
            val from = LocalDate.of(yy, m, 1)
            return range(from, from.plusMonths(1), "${MONTHS[m - 1]} $yy") to 1
        }

        // Anno: "2024", "nel 2024" (la preposizione è una parola vuota)
        val y = year(t0)
        if (y != null) return range(LocalDate.of(y, 1, 1), LocalDate.of(y + 1, 1, 1), "$y") to 1

        return null
    }

    private val SEASONS = setOf("estate", "inverno", "primavera", "autunno")

    private fun season(
        name: String,
        year: Int,
        range: (LocalDate, LocalDate, String) -> DateRange,
    ): DateRange? = when (name) {
        "primavera" -> range(LocalDate.of(year, 3, 21), LocalDate.of(year, 6, 21), "primavera $year")
        "estate" -> range(LocalDate.of(year, 6, 1), LocalDate.of(year, 9, 21), "estate $year")
        "autunno" -> range(LocalDate.of(year, 9, 21), LocalDate.of(year, 12, 21), "autunno $year")
        "inverno" -> range(LocalDate.of(year - 1, 12, 1), LocalDate.of(year, 3, 21), "inverno $year")
        else -> null
    }

    // ---- Inglese: «last summer», «march 2024», «the last 3 weeks», «from 2019 to 2021»… ----

    private val MONTHS_EN = listOf("january", "february", "march", "april", "may", "june",
        "july", "august", "september", "october", "november", "december")
    private val MONTHS_SHORT_EN = listOf("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")
    private val SEASONS_EN = mapOf("summer" to "estate", "winter" to "inverno", "spring" to "primavera", "autumn" to "autunno", "fall" to "autunno")
    private val NUMBER_WORDS = mapOf("one" to 1, "two" to 2, "three" to 3, "four" to 4, "five" to 5, "six" to 6,
        "seven" to 7, "eight" to 8, "nine" to 9, "ten" to 10, "twelve" to 12)

    private fun monthEN(t: String): Int? {
        if (t == "may" || t == "mar") return null // «may» e «mar» sono anche parole comuni
        MONTHS_EN.indexOf(t).takeIf { it >= 0 }?.let { return it + 1 }
        MONTHS_SHORT_EN.indexOf(t).takeIf { it >= 0 }?.let { return it + 1 }
        return if (t == "sept") 9 else null
    }

    fun matchEnglish(tokens: List<String>, start: Int, today: LocalDate, zone: ZoneId): Pair<DateRange, Int>? {
        fun at(k: Int) = tokens.getOrNull(start + k)
        fun range(from: LocalDate, toExclusive: LocalDate, label: String) = DateRange(
            from.atStartOfDay(zone).toInstant().toEpochMilli(), toExclusive.atStartOfDay(zone).toInstant().toEpochMilli(), label)
        fun season(en: String, y: Int): DateRange? {
            val name = if (en == "fall") "autumn" else en
            return when (SEASONS_EN[en]) {
                "primavera" -> range(LocalDate.of(y, 3, 21), LocalDate.of(y, 6, 21), "spring $y")
                "estate" -> range(LocalDate.of(y, 6, 1), LocalDate.of(y, 9, 21), "summer $y")
                "autunno" -> range(LocalDate.of(y, 9, 21), LocalDate.of(y, 12, 21), "$name $y")
                "inverno" -> range(LocalDate.of(y - 1, 12, 1), LocalDate.of(y, 3, 21), "winter $y")
                else -> null
            }
        }
        val t0 = at(0) ?: return null
        val t1 = at(1)
        val t2 = at(2)
        val tomorrow = today.plusDays(1)
        val todayMs = today.atStartOfDay(zone).toInstant().toEpochMilli()
        val monday = today.with(TemporalAdjusters.previousOrSame(java.time.DayOfWeek.MONDAY))

        when (t0) {
            "today", "tonight" -> return range(today, tomorrow, "today") to 1
            "yesterday" -> return range(today.minusDays(1), today, "yesterday") to 1
        }
        if (t0 == "this") {
            when {
                t1 in setOf("morning", "evening", "afternoon") -> return range(today, tomorrow, "today") to 2
                t1 == "week" -> return range(monday, tomorrow, "this week") to 2
                t1 == "month" -> return range(today.withDayOfMonth(1), tomorrow, "this month") to 2
                t1 == "year" -> return range(today.withDayOfYear(1), tomorrow, "this year") to 2
                t1 != null && t1 in SEASONS_EN -> return season(t1, today.year)?.let { it to 2 }
            }
        }
        if (t0 == "last" || t0 == "past" || t0 == "previous") {
            when {
                t1 == "week" -> return range(monday.minusWeeks(1), monday, "last week") to 2
                t1 == "month" -> { val f = today.withDayOfMonth(1); return range(f.minusMonths(1), f, "last month") to 2 }
                t1 == "year" -> return range(LocalDate.of(today.year - 1, 1, 1), LocalDate.of(today.year, 1, 1), "last year") to 2
                t1 != null && t1 in SEASONS_EN -> {
                    val c = season(t1, today.year) ?: return null
                    return (if (c.toMs <= todayMs) c else season(t1, today.year - 1)!!) to 2
                }
            }
            val n = t1?.let { it.toIntOrNull() ?: NUMBER_WORDS[it] }
            val unit = if (n != null) t2 else t1
            val count = n ?: 1
            val used = if (n != null) 3 else 2
            val from = when (unit) {
                "days", "day" -> today.minusDays(count.toLong() - 1)
                "weeks" -> today.minusWeeks(count.toLong())
                "months" -> today.minusMonths(count.toLong())
                "years" -> today.minusYears(count.toLong())
                else -> return null
            }
            return range(from, tomorrow, "last $count $unit") to used
        }
        if ((t0 == "from" || t0 == "between") && year(t1) != null && t2 in setOf("to", "and", "until") && year(at(3)) != null) {
            val y1 = year(t1)!!; val y2 = year(at(3))!!
            return range(LocalDate.of(minOf(y1, y2), 1, 1), LocalDate.of(maxOf(y1, y2) + 1, 1, 1), "$y1–$y2") to 4
        }
        if (t0 in SEASONS_EN) {
            year(t1)?.let { y -> return season(t0, y)?.let { it to 2 } }
            val c = season(t0, today.year)
            if (c != null) return (if (c.fromMs <= todayMs) c else season(t0, today.year - 1)!!) to 1
        }
        var m = monthEN(t0)
        if (m == null && (t0 == "may" || t0 == "mar") && (year(t1) != null || at(-1) in setOf("in", "of", "during"))) {
            m = if (t0 == "may") 5 else 3
        }
        if (m != null) {
            val name = MONTHS_EN[m - 1].replaceFirstChar { it.uppercase() }
            val y = year(t1)
            if (y != null) { val from = LocalDate.of(y, m, 1); return range(from, from.plusMonths(1), "$name $y") to 2 }
            val yy = if (m <= today.monthValue) today.year else today.year - 1
            val from = LocalDate.of(yy, m, 1)
            return range(from, from.plusMonths(1), "$name $yy") to 1
        }
        return null
    }
}
