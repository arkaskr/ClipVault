package com.clipvault.android.network

import kotlinx.serialization.Serializable

@Serializable
data class PairingQrPayload(
    val v: Int = 1,
    val deviceId: String,
    val deviceName: String,
    val hosts: List<String> = emptyList(),
    val port: Int,
    val token: String,
    val certFp: String? = null,
)

@Serializable
data class PingResponse(
    val app: String,
    val deviceName: String,
    val version: String,
    val serverTime: Long,
)

@Serializable
data class TextClipRequest(
    val text: String,
    val contentHash: String,
    val deviceName: String,
    val createdAt: Long,
)

@Serializable
data class ClipUploadResponse(
    val status: String,
    val deduplicated: Boolean = false,
    val id: Long? = null,
)
