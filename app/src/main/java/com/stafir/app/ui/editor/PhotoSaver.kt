package com.stafir.app.ui.editor

import com.stafir.domain.L

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.provider.MediaStore
import android.util.Log
import androidx.exifinterface.media.ExifInterface
import com.stafir.core.db.MediaEntity
import com.stafir.core.media.contentUri
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Carica le foto da modificare e salva il risultato come NUOVA foto: l'originale resta com'è.
 * La copia tiene data di scatto, luogo e dati della fotocamera dell'originale, così nella griglia
 * compare accanto all'originale e si trova con le stesse ricerche.
 */
object PhotoSaver {
    private const val TAG = "PhotoSaver"
    /** Lato lungo massimo dell'immagine salvata (16 megapixel in 4:3): oltre servirebbe troppa memoria. */
    const val MAX_SAVE_SIDE = 4096

    /** Decodifica la foto (già ruotata secondo l'EXIF) con il lato lungo al massimo [maxSide]. */
    fun load(ctx: Context, uri: Uri, maxSide: Int): Bitmap {
        val source = ImageDecoder.createSource(ctx.contentResolver, uri)
        return ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE // serve per leggere e modificare i pixel
            decoder.isMutableRequired = false
            val long = maxOf(info.size.width, info.size.height)
            if (long > maxSide) {
                val k = maxSide.toFloat() / long
                decoder.setTargetSize((info.size.width * k).toInt().coerceAtLeast(1), (info.size.height * k).toInt().coerceAtLeast(1))
            }
        }.let { if (it.config == Bitmap.Config.ARGB_8888) it else it.copy(Bitmap.Config.ARGB_8888, false) }
    }

    /** Salva [bitmap] come nuova foto accanto a [original]. Restituisce l'indirizzo della copia. */
    fun saveCopy(ctx: Context, original: MediaEntity, bitmap: Bitmap, png: Boolean): Uri {
        val resolver = ctx.contentResolver
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.ROOT).format(Date())
        val base = original.displayName.substringBeforeLast('.').take(60)
        val name = "${base}_modificata_$stamp.${if (png) "png" else "jpg"}"
        // Le app possono creare foto solo in DCIM/ e Pictures/: altrimenti (es. cartelle di WhatsApp) va in Pictures/Stafir.
        val folder = original.relativePath.takeIf { it.startsWith("DCIM/") || it.startsWith("Pictures/") } ?: "Pictures/Stafir/"
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, name)
            put(MediaStore.Images.Media.MIME_TYPE, if (png) "image/png" else "image/jpeg")
            put(MediaStore.Images.Media.RELATIVE_PATH, folder)
            put(MediaStore.Images.Media.DATE_TAKEN, original.dateTaken)
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = try {
            resolver.insert(collection, values)
        } catch (e: Exception) {
            Log.w(TAG, "Cartella $folder non disponibile, salvo in Pictures/Stafir", e)
            null
        } ?: run {
            values.put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Stafir/")
            resolver.insert(collection, values) ?: error("Impossibile creare il file")
        }
        try {
            resolver.openOutputStream(uri)!!.use { out ->
                val ok = bitmap.compress(if (png) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG, 95, out)
                check(ok) { L("Compressione non riuscita") }
            }
            if (!png) copyExif(ctx, original, uri)
            resolver.update(uri, ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            runCatching { resolver.delete(uri, null, null) }
            throw e
        }
        return uri
    }

    /** Copia data di scatto, luogo e dati della fotocamera dall'originale alla copia. */
    private fun copyExif(ctx: Context, original: MediaEntity, target: Uri) {
        try {
            val src = original.contentUri()
            val input = try {
                ctx.contentResolver.openInputStream(MediaStore.setRequireOriginal(src)) // con il luogo
            } catch (_: SecurityException) {
                ctx.contentResolver.openInputStream(src)
            } ?: return
            val from = input.use { ExifInterface(it) }
            ctx.contentResolver.openFileDescriptor(target, "rw")?.use { fd ->
                val to = ExifInterface(fd.fileDescriptor)
                EXIF_TAGS.forEach { tag -> from.getAttribute(tag)?.let { to.setAttribute(tag, it) } }
                // i pixel sono già girati nel verso giusto
                to.setAttribute(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL.toString())
                to.setAttribute(ExifInterface.TAG_SOFTWARE, L("Stafir"))
                to.saveAttributes()
            }
        } catch (e: Exception) {
            Log.w(TAG, "Dati EXIF non copiati", e)
        }
    }

    private val EXIF_TAGS = listOf(
        ExifInterface.TAG_DATETIME_ORIGINAL, ExifInterface.TAG_DATETIME_DIGITIZED, ExifInterface.TAG_DATETIME,
        ExifInterface.TAG_OFFSET_TIME_ORIGINAL, ExifInterface.TAG_OFFSET_TIME,
        ExifInterface.TAG_MAKE, ExifInterface.TAG_MODEL,
        ExifInterface.TAG_F_NUMBER, ExifInterface.TAG_EXPOSURE_TIME, ExifInterface.TAG_PHOTOGRAPHIC_SENSITIVITY,
        ExifInterface.TAG_FOCAL_LENGTH,
        ExifInterface.TAG_GPS_LATITUDE, ExifInterface.TAG_GPS_LATITUDE_REF,
        ExifInterface.TAG_GPS_LONGITUDE, ExifInterface.TAG_GPS_LONGITUDE_REF,
        ExifInterface.TAG_GPS_ALTITUDE, ExifInterface.TAG_GPS_ALTITUDE_REF,
        ExifInterface.TAG_GPS_TIMESTAMP, ExifInterface.TAG_GPS_DATESTAMP,
    )
}
