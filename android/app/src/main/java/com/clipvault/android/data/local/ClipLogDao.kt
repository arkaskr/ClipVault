package com.clipvault.android.data.local

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import kotlinx.coroutines.flow.Flow

@Dao
interface ClipLogDao {
    @Query("SELECT * FROM clip_logs ORDER BY createdAt DESC LIMIT 50")
    fun observeRecent(): Flow<List<ClipLogEntity>>

    @Query("SELECT * FROM clip_logs WHERE status IN ('pending', 'failed') ORDER BY createdAt ASC")
    suspend fun getPending(): List<ClipLogEntity>

    @Query("SELECT EXISTS(SELECT 1 FROM clip_logs WHERE contentHash = :hash)")
    suspend fun existsByHash(hash: String): Boolean

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun insert(entity: ClipLogEntity): Long

    @Query("UPDATE clip_logs SET status = :status, errorMessage = :error WHERE contentHash = :hash")
    suspend fun updateStatusByHash(hash: String, status: String, error: String? = null)

    @Query("DELETE FROM clip_logs")
    suspend fun clearAll()
}
