package com.stafir.core.db

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Transaction
import kotlinx.coroutines.flow.Flow

@Dao
abstract class AlbumDao {

    @Query(
        """
        SELECT a.id, a.name,
          (SELECT COUNT(*) FROM album_item i JOIN media m ON m.id = i.mediaId WHERE i.albumId = a.id) AS count,
          c.id AS coverId, c.isVideo AS coverIsVideo, c.dateModified AS coverDateModified
        FROM album a
        LEFT JOIN media c ON c.id = (
          SELECT m.id FROM album_item i JOIN media m ON m.id = i.mediaId WHERE i.albumId = a.id
          ORDER BY m.dateTaken DESC, m.id DESC LIMIT 1)
        ORDER BY a.updatedAt DESC, a.id DESC
        """,
    )
    abstract fun albums(): Flow<List<AlbumWithCover>>

    @Query("SELECT * FROM album WHERE id = :id")
    abstract fun album(id: Long): Flow<AlbumEntity?>

    @Query("SELECT * FROM album WHERE name = :name COLLATE NOCASE LIMIT 1")
    abstract suspend fun byName(name: String): AlbumEntity?

    @Query("SELECT name FROM album ORDER BY name COLLATE NOCASE")
    abstract suspend fun names(): List<String>

    @Insert
    abstract suspend fun insert(album: AlbumEntity): Long

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    protected abstract suspend fun insertItems(items: List<AlbumItemEntity>): List<Long>

    @Query("UPDATE album SET updatedAt = :time WHERE id = :id")
    protected abstract suspend fun touch(id: Long, time: Long)

    @Query("UPDATE album SET name = :name, updatedAt = :time WHERE id = :id")
    abstract suspend fun rename(id: Long, name: String, time: Long = System.currentTimeMillis())

    @Query("DELETE FROM album_item WHERE albumId = :albumId AND mediaId IN (:ids)")
    protected abstract suspend fun deleteItems(albumId: Long, ids: List<Long>)

    @Query("DELETE FROM album_item WHERE albumId = :id")
    protected abstract suspend fun deleteAllItems(id: Long)

    @Query("DELETE FROM album WHERE id = :id")
    protected abstract suspend fun deleteAlbum(id: Long)

    @Query("SELECT COUNT(*) FROM album_item i JOIN media m ON m.id = i.mediaId WHERE i.albumId = :id")
    abstract suspend fun count(id: Long): Int

    /** Toglie dagli album i file che non esistono più sul telefono. */
    @Query("DELETE FROM album_item WHERE mediaId NOT IN (SELECT id FROM media)")
    abstract suspend fun removeMissing()

    /** Aggiunge i file all'album (quelli già presenti restano una volta sola); restituisce quanti sono nuovi. */
    @Transaction
    open suspend fun add(albumId: Long, ids: Collection<Long>): Int {
        val now = System.currentTimeMillis()
        var added = 0
        ids.chunked(500).forEach { chunk ->
            added += insertItems(chunk.map { AlbumItemEntity(albumId, it, now) }).count { it != -1L }
        }
        touch(albumId, now)
        return added
    }

    @Transaction
    open suspend fun remove(albumId: Long, ids: Collection<Long>) {
        ids.chunked(500).forEach { deleteItems(albumId, it) }
        touch(albumId, System.currentTimeMillis())
    }

    /** Elimina l'album (non i file, che restano nel telefono). */
    @Transaction
    open suspend fun delete(id: Long) {
        deleteAllItems(id)
        deleteAlbum(id)
    }

    /** Crea l'album se non c'è (senza distinguere maiuscole): restituisce l'id e se è nuovo. */
    @Transaction
    open suspend fun getOrCreate(name: String): Pair<Long, Boolean> {
        byName(name)?.let { return it.id to false }
        val now = System.currentTimeMillis()
        return insert(AlbumEntity(name = name, createdAt = now, updatedAt = now)) to true
    }
}
