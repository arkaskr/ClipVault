package com.clipvault.android.data.local

import android.content.Context
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.clipvault.android.core.Constants
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

private val Context.dataStore by preferencesDataStore(name = "clipvault_sync_prefs")

data class PairingConfig(
    val deviceId: String,
    val deviceName: String,
    val hosts: List<String>,
    val port: Int,
    val token: String,
    val lastActiveHost: String? = null,
)

data class SyncSettings(
    val syncEnabled: Boolean = true,
    val autoSyncScreenshots: Boolean = true,
    val autoSyncCamera: Boolean = true,
    val compressLargePhotos: Boolean = true,
    val autoCopyAccessibility: Boolean = false,
)

class SyncPreferences(private val context: Context) {
    private object Keys {
        val DEVICE_ID = stringPreferencesKey("device_id")
        val DEVICE_NAME = stringPreferencesKey("device_name")
        val HOSTS = stringPreferencesKey("hosts_csv")
        val PORT = intPreferencesKey("port")
        val TOKEN = stringPreferencesKey("token")
        val LAST_HOST = stringPreferencesKey("last_active_host")

        val SYNC_ENABLED = booleanPreferencesKey("sync_enabled")
        val AUTO_SCREENSHOTS = booleanPreferencesKey("auto_screenshots")
        val AUTO_CAMERA = booleanPreferencesKey("auto_camera")
        val COMPRESS_PHOTOS = booleanPreferencesKey("compress_photos")
        val AUTO_COPY_ACCESSIBILITY = booleanPreferencesKey("auto_copy_accessibility")
    }

    val pairingConfigFlow: Flow<PairingConfig?> = context.dataStore.data.map { prefs ->
        val token = prefs[Keys.TOKEN] ?: return@map null
        val deviceId = prefs[Keys.DEVICE_ID] ?: return@map null
        val hosts = prefs[Keys.HOSTS].orEmpty().split(",").map { it.trim() }.filter { it.isNotEmpty() }
        PairingConfig(
            deviceId = deviceId,
            deviceName = prefs[Keys.DEVICE_NAME] ?: "Mac",
            hosts = hosts,
            port = prefs[Keys.PORT] ?: Constants.DEFAULT_PORT,
            token = token,
            lastActiveHost = prefs[Keys.LAST_HOST],
        )
    }

    val settingsFlow: Flow<SyncSettings> = context.dataStore.data.map { prefs ->
        SyncSettings(
            syncEnabled = prefs[Keys.SYNC_ENABLED] ?: true,
            autoSyncScreenshots = prefs[Keys.AUTO_SCREENSHOTS] ?: true,
            autoSyncCamera = prefs[Keys.AUTO_CAMERA] ?: true,
            compressLargePhotos = prefs[Keys.COMPRESS_PHOTOS] ?: true,
            autoCopyAccessibility = prefs[Keys.AUTO_COPY_ACCESSIBILITY] ?: false,
        )
    }

    suspend fun getPairingConfig(): PairingConfig? = pairingConfigFlow.first()

    suspend fun getSettings(): SyncSettings = settingsFlow.first()

    suspend fun savePairing(config: PairingConfig) {
        context.dataStore.edit { prefs ->
            prefs[Keys.DEVICE_ID] = config.deviceId
            prefs[Keys.DEVICE_NAME] = config.deviceName
            prefs[Keys.HOSTS] = config.hosts.joinToString(",")
            prefs[Keys.PORT] = config.port
            prefs[Keys.TOKEN] = config.token
            config.lastActiveHost?.let { prefs[Keys.LAST_HOST] = it }
        }
    }

    suspend fun updateLastActiveHost(host: String) {
        context.dataStore.edit { prefs ->
            prefs[Keys.LAST_HOST] = host
        }
    }

    suspend fun clearPairing() {
        context.dataStore.edit { prefs ->
            prefs.remove(Keys.DEVICE_ID)
            prefs.remove(Keys.DEVICE_NAME)
            prefs.remove(Keys.HOSTS)
            prefs.remove(Keys.PORT)
            prefs.remove(Keys.TOKEN)
            prefs.remove(Keys.LAST_HOST)
        }
    }

    suspend fun setSyncEnabled(enabled: Boolean) {
        context.dataStore.edit { it[Keys.SYNC_ENABLED] = enabled }
    }

    suspend fun setAutoSyncScreenshots(enabled: Boolean) {
        context.dataStore.edit { it[Keys.AUTO_SCREENSHOTS] = enabled }
    }

    suspend fun setAutoSyncCamera(enabled: Boolean) {
        context.dataStore.edit { it[Keys.AUTO_CAMERA] = enabled }
    }

    suspend fun setCompressLargePhotos(enabled: Boolean) {
        context.dataStore.edit { it[Keys.COMPRESS_PHOTOS] = enabled }
    }

    suspend fun setAutoCopyAccessibility(enabled: Boolean) {
        context.dataStore.edit { it[Keys.AUTO_COPY_ACCESSIBILITY] = enabled }
    }
}
