package com.stafir.core.geo

import android.content.Context
import android.util.Log
import java.util.Locale
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.sqrt

data class Place(val city: String?, val region: String?, val country: String?, val countryCode: String?)

/**
 * Trova città, regione e paese a partire dalle coordinate GPS SENZA internet,
 * usando l'elenco GeoNames delle città (incluso nell'app, ~30.000 città).
 */
class OfflineGeocoder(private val context: Context) {

    private class Data(
        val lat: FloatArray,
        val lon: FloatArray,
        val name: Array<String>,
        val cc: Array<String>,
        val admin: Array<String>,
        val grid: HashMap<Int, IntArray>,
    )

    @Volatile private var data: Data? = null
    @Volatile private var loadFailed = false

    val isAvailable: Boolean get() = ensureLoaded() != null

    private fun cellKey(lat: Double, lon: Double): Int {
        val a = floor(lat).toInt() + 90
        val b = floor(lon).toInt() + 180
        return a * 400 + b
    }

    @Synchronized
    private fun ensureLoaded(): Data? {
        data?.let { return it }
        if (loadFailed) return null
        return try {
            val lat = ArrayList<Float>(40000); val lon = ArrayList<Float>(40000)
            val name = ArrayList<String>(40000); val cc = ArrayList<String>(40000); val admin = ArrayList<String>(40000)
            context.assets.open(ASSET).bufferedReader().useLines { lines ->
                lines.forEach { line ->
                    val p = line.split('\t')
                    if (p.size >= 5) {
                        name += p[0]; lat += p[1].toFloat(); lon += p[2].toFloat(); cc += p[3]; admin += p[4]
                    }
                }
            }
            val buckets = HashMap<Int, MutableList<Int>>()
            for (i in lat.indices) buckets.getOrPut(cellKey(lat[i].toDouble(), lon[i].toDouble())) { mutableListOf() } += i
            Data(
                lat.toFloatArray(), lon.toFloatArray(), name.toTypedArray(), cc.toTypedArray(), admin.toTypedArray(),
                HashMap(buckets.mapValues { it.value.toIntArray() }),
            ).also { data = it }
        } catch (e: Exception) {
            Log.w("OfflineGeocoder", "Dati geografici non disponibili: ${e.message}")
            loadFailed = true
            null
        }
    }

    fun lookup(latitude: Double, longitude: Double): Place? {
        if (latitude == 0.0 && longitude == 0.0) return null
        val d = ensureLoaded() ?: return null
        var best = -1
        var bestDist = Double.MAX_VALUE
        val cosLat = cos(Math.toRadians(latitude))
        for (radius in 1..3) {
            for (da in -radius..radius) for (db in -radius..radius) {
                if (radius > 1 && kotlin.math.abs(da) < radius && kotlin.math.abs(db) < radius) continue
                val bucket = d.grid[cellKey(latitude + da, longitude + db)] ?: continue
                for (i in bucket) {
                    val dy = d.lat[i] - latitude
                    val dx = (d.lon[i] - longitude) * cosLat
                    val dist = dx * dx + dy * dy
                    if (dist < bestDist) { bestDist = dist; best = i }
                }
            }
            if (best >= 0 && radius >= 1 && sqrt(bestDist) * 111.0 < radius * 80.0) break
        }
        if (best < 0) return null
        val km = sqrt(bestDist) * 111.0
        val countryCode = d.cc[best]
        val country = Locale("", countryCode).getDisplayCountry(Locale.ITALIAN).takeIf { it.isNotBlank() && it != countryCode }
        val region = d.admin[best].takeIf { it.isNotBlank() }?.let { ItalianNames.region(it) }
        // Oltre 40 km dalla città più vicina mostriamo solo regione e paese.
        val city = if (km <= 40.0) ItalianNames.city(d.name[best]) else null
        return Place(city, region, country, countryCode)
    }

    companion object {
        const val ASSET = "geo/cities.tsv"
    }
}

/** Nomi italiani per luoghi che GeoNames riporta in inglese (l'elenco sta in [com.stafir.domain.PlaceNames]). */
object ItalianNames {
    fun region(name: String): String = com.stafir.domain.PlaceNames.region(name)
    fun city(name: String): String = com.stafir.domain.PlaceNames.city(name)

    /** Alias per la ricerca: anche il nome inglese porta al luogo italiano (città, regioni e paesi). */
    val searchAliases: Map<String, String> get() = com.stafir.domain.PlaceNames.searchAliases
}
