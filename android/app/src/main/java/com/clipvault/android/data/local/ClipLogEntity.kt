package com.clipvault.android.data.local

import androidx.room.Entity
import androidx.room.Index
import androidx.room.PrimaryKey

@Entity(
    tableName = "clip_logs",
    indices = [Index(value = ["contentHash"], unique = true)]
)
data class ClipLogEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val kind: String,               // "text" | "image"
    val source: String,             // "clipboard" | "share" | "screenshot" | "camera" | "auto"
    val preview: String,            // Short text snippet or image dimensions label
    val textPayload: String?,       // Raw text for retries
    val imageUri: String?,          // Content URI string for retries
    val contentHash: String,
    val status: String,             // "sent" | "pending" | "failed"
    val errorMessage: String? = null,
    val createdAt: Long = System.currentTimeMillis(),
)
