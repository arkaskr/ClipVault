package com.clipvault.android.data.repository

import android.content.Context
import android.net.Uri
import android.os.Build
import com.clipvault.android.core.HashUtils
import com.clipvault.android.core.ImageUtils
import com.clipvault.android.data.local.AppDatabase
import com.clipvault.android.data.local.ClipLogEntity
import com.clipvault.android.data.local.PairingConfig
import com.clipvault.android.data.local.SyncPreferences
import com.clipvault.android.data.local.SyncSettings
import com.clipvault.android.network.DiscoveredMac
import com.clipvault.android.network.MacDiscovery
import com.clipvault.android.network.SyncApiClient
import com.clipvault.android.network.TextClipRequest
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

sealed interface ConnectionState {
    data object Unpaired : ConnectionState
    data object Disconnected : ConnectionState
    data object Searching : ConnectionState
    data class Connected(val macName: String, val host: String, val port: Int) : ConnectionState
}

class SyncRepository(
    private val context: Context,
    val preferences: SyncPreferences,
    private val database: AppDatabase,
    private val apiClient: SyncApiClient,
    private val discovery: MacDiscovery,
) {
    private val dao = database.clipLogDao()

    private val _connectionState = MutableStateFlow<ConnectionState>(ConnectionState.Unpaired)
    val connectionState: StateFlow<ConnectionState> = _connectionState.asStateFlow()

    val recentLogsFlow: Flow<List<ClipLogEntity>> = dao.observeRecent()
    val pairingConfigFlow: Flow<PairingConfig?> = preferences.pairingConfigFlow
    val settingsFlow: Flow<SyncSettings> = preferences.settingsFlow

    val androidDeviceName: String
        get() = listOfNotNull(Build.MANUFACTURER, Build.MODEL)
            .joinToString(" ")
            .replaceFirstChar { it.uppercase() }
            .ifBlank { "Android Phone" }

    suspend fun refreshConnection(): DiscoveredMac? {
        val config = preferences.getPairingConfig()
        if (config == null) {
            _connectionState.value = ConnectionState.Unpaired
            return null
        }

        _connectionState.value = ConnectionState.Searching
        val mac = discovery.findReachableMac(config, androidDeviceName)
        if (mac != null) {
            preferences.updateLastActiveHost(mac.host)
            _connectionState.value = ConnectionState.Connected(mac.deviceName, mac.host, mac.port)
        } else {
            _connectionState.value = ConnectionState.Disconnected
        }
        return mac
    }

    suspend fun sendText(text: String, source: String): Boolean {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) return false

        val hash = HashUtils.sha256Hex(trimmed)
        val preview = trimmed.replace("\n", " ").take(120)
        val entity = ClipLogEntity(
            kind = "text",
            source = source,
            preview = preview,
            textPayload = trimmed,
            imageUri = null,
            contentHash = hash,
            status = "pending",
        )
        dao.insert(entity)

        return deliverText(trimmed, hash)
    }

    suspend fun sendImage(uri: Uri, source: String): Boolean {
        val settings = preferences.getSettings()
        val prepared = ImageUtils.prepareImage(
            context = context,
            uri = uri,
            compressLargePhotos = settings.compressLargePhotos,
        ) ?: return false

        val hash = HashUtils.sha256Hex(prepared.bytes)
        if (dao.existsByHash(hash)) return true

        val label = "${prepared.width} × ${prepared.height} (${source.replaceFirstChar { it.uppercase() }})"
        dao.insert(
            ClipLogEntity(
                kind = "image",
                source = source,
                preview = label,
                textPayload = null,
                imageUri = uri.toString(),
                contentHash = hash,
                status = "pending",
            )
        )

        return deliverImage(prepared.bytes, prepared.contentType, prepared.width, prepared.height, source, hash)
    }

    suspend fun flushPendingQueue() {
        val pending = dao.getPending()
        if (pending.isEmpty()) return
        val config = preferences.getPairingConfig() ?: return
        val mac = refreshConnection() ?: return

        for (item in pending) {
            if (item.kind == "text" && !item.textPayload.isNullOrBlank()) {
                val result = apiClient.sendText(
                    host = mac.host,
                    port = mac.port,
                    token = config.token,
                    payload = TextClipRequest(
                        text = item.textPayload,
                        contentHash = item.contentHash,
                        deviceName = androidDeviceName,
                        createdAt = item.createdAt,
                    ),
                )
                if (result.isSuccess) {
                    dao.updateStatusByHash(item.contentHash, "sent")
                } else {
                    dao.updateStatusByHash(item.contentHash, "failed", result.exceptionOrNull()?.message)
                }
            } else if (item.kind == "image" && !item.imageUri.isNullOrBlank()) {
                val settings = preferences.getSettings()
                val prepared = ImageUtils.prepareImage(
                    context = context,
                    uri = Uri.parse(item.imageUri),
                    compressLargePhotos = settings.compressLargePhotos,
                )
                if (prepared == null) {
                    dao.updateStatusByHash(item.contentHash, "failed", "Image unavailable")
                    continue
                }
                val result = apiClient.sendImage(
                    host = mac.host,
                    port = mac.port,
                    token = config.token,
                    deviceName = androidDeviceName,
                    source = item.source,
                    imageBytes = prepared.bytes,
                    contentType = prepared.contentType,
                    width = prepared.width,
                    height = prepared.height,
                    contentHash = item.contentHash,
                )
                if (result.isSuccess) {
                    dao.updateStatusByHash(item.contentHash, "sent")
                } else {
                    dao.updateStatusByHash(item.contentHash, "failed", result.exceptionOrNull()?.message)
                }
            }
        }
    }

    suspend fun clearLogs() = dao.clearAll()

    private suspend fun deliverText(text: String, hash: String): Boolean {
        val config = preferences.getPairingConfig()
        if (config == null) {
            dao.updateStatusByHash(hash, "failed", "Not paired")
            return false
        }
        val mac = refreshConnection()
        if (mac == null) {
            dao.updateStatusByHash(hash, "pending", "Mac unreachable")
            return false
        }

        val result = apiClient.sendText(
            host = mac.host,
            port = mac.port,
            token = config.token,
            payload = TextClipRequest(
                text = text,
                contentHash = hash,
                deviceName = androidDeviceName,
                createdAt = System.currentTimeMillis(),
            ),
        )
        return if (result.isSuccess) {
            dao.updateStatusByHash(hash, "sent")
            true
        } else {
            dao.updateStatusByHash(hash, "failed", result.exceptionOrNull()?.message)
            false
        }
    }

    private suspend fun deliverImage(
        bytes: ByteArray,
        contentType: String,
        width: Int,
        height: Int,
        source: String,
        hash: String,
    ): Boolean {
        val config = preferences.getPairingConfig()
        if (config == null) {
            dao.updateStatusByHash(hash, "failed", "Not paired")
            return false
        }
        val mac = refreshConnection()
        if (mac == null) {
            dao.updateStatusByHash(hash, "pending", "Mac unreachable")
            return false
        }

        val result = apiClient.sendImage(
            host = mac.host,
            port = mac.port,
            token = config.token,
            deviceName = androidDeviceName,
            source = source,
            imageBytes = bytes,
            contentType = contentType,
            width = width,
            height = height,
            contentHash = hash,
        )
        return if (result.isSuccess) {
            dao.updateStatusByHash(hash, "sent")
            true
        } else {
            dao.updateStatusByHash(hash, "failed", result.exceptionOrNull()?.message)
            false
        }
    }
}
