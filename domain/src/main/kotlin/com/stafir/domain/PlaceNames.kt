package com.stafir.domain

import java.util.Locale

/**
 * Nomi dei luoghi: nell'archivio sono salvati in italiano («Roma», «Sicilia», «Italia»);
 * qui ci sono i nomi inglesi, per cercare «Rome», «Sicily», «Italy» e per mostrarli in inglese.
 */
object PlaceNames {
    private val regions = mapOf(
        "Lombardy" to "Lombardia", "Piedmont" to "Piemonte", "Apulia" to "Puglia", "Sardinia" to "Sardegna",
        "Sicily" to "Sicilia", "Tuscany" to "Toscana", "Aosta Valley" to "Valle d'Aosta",
        "Trentino-Alto Adige" to "Trentino-Alto Adige", "Friuli Venezia Giulia" to "Friuli-Venezia Giulia",
        "Emilia-Romagna" to "Emilia-Romagna", "Latium" to "Lazio", "The Marches" to "Marche",
        "Bavaria" to "Baviera", "Catalonia" to "Catalogna", "Andalusia" to "Andalusia", "Brittany" to "Bretagna",
        "Normandy" to "Normandia", "Provence-Alpes-Côte d'Azur" to "Provenza-Alpi-Costa Azzurra",
        "Corsica" to "Corsica", "Canary Islands" to "Canarie", "Balearic Islands" to "Baleari",
        "Crete" to "Creta", "England" to "Inghilterra", "Scotland" to "Scozia", "Wales" to "Galles",
        "Ile-de-France" to "Île-de-France", "Île-de-France" to "Île-de-France",
    )
    private val cities = mapOf(
        "Rome" to "Roma", "Milan" to "Milano", "Naples" to "Napoli", "Turin" to "Torino", "Florence" to "Firenze",
        "Venice" to "Venezia", "Genoa" to "Genova", "Padua" to "Padova", "Syracuse" to "Siracusa", "Mantua" to "Mantova",
        "Leghorn" to "Livorno", "London" to "Londra", "Paris" to "Parigi", "Munich" to "Monaco di Baviera",
        "Lisbon" to "Lisbona", "Athens" to "Atene", "Barcelona" to "Barcellona", "Seville" to "Siviglia",
        "Brussels" to "Bruxelles", "Geneva" to "Ginevra", "Zurich" to "Zurigo", "Moscow" to "Mosca",
        "New York City" to "New York", "Berlin" to "Berlino", "Prague" to "Praga", "Warsaw" to "Varsavia",
        "Copenhagen" to "Copenaghen", "Stockholm" to "Stoccolma", "Edinburgh" to "Edimburgo", "Marseille" to "Marsiglia",
        "Nice" to "Nizza", "Cologne" to "Colonia", "Hamburg" to "Amburgo", "Beijing" to "Pechino", "Cairo" to "Il Cairo",
        "Vienna" to "Vienna", "Lyon" to "Lione", "Bern" to "Berna", "Lucerne" to "Lucerna", "Dubrovnik" to "Ragusa (Dubrovnik)",
        "Split" to "Spalato", "Ljubljana" to "Lubiana", "Nuremberg" to "Norimberga", "The Hague" to "L'Aia",
        "Bucharest" to "Bucarest", "Belgrade" to "Belgrado", "Istanbul" to "Istanbul", "Saint Petersburg" to "San Pietroburgo",
    )

    fun region(name: String): String = regions[name] ?: name
    fun city(name: String): String = cities[name] ?: name

    /** Paesi: nome italiano → nome inglese (dal sistema, per tutti i codici ISO). */
    private val countries: Map<String, String> by lazy {
        val it = Locale.ITALIAN; val en = Locale.ENGLISH
        Locale.getISOCountries().associate { code ->
            val l = Locale("", code)
            l.getDisplayCountry(it) to l.getDisplayCountry(en)
        }.filter { (a, b) -> a.isNotBlank() && b.isNotBlank() && a != b } + ("Città del Vaticano" to "Vatican City")
    }

    /** Alias per la ricerca: nome inglese → nome italiano. */
    val searchAliases: Map<String, String> by lazy {
        cities + regions + countries.entries.associate { (itName, enName) -> enName to itName }
    }

    private val toEnglish: Map<String, String> by lazy {
        val m = HashMap<String, String>()
        countries.forEach { (i, e) -> m[i] = e }
        regions.forEach { (e, i) -> if (e != i) m.putIfAbsent(i, e) }
        cities.forEach { (e, i) -> if (e != i) m[i] = e }
        m
    }

    /** Nome inglese di un luogo salvato in italiano, se diverso. */
    fun english(italianName: String): String? = toEnglish[italianName]

    /** Nome del luogo nella lingua dell'interfaccia. */
    fun display(italianName: String): String =
        if (Lang.current == Lang.IT) italianName else toEnglish[italianName] ?: italianName
}
