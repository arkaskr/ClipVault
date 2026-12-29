package com.clipvault.android.ui.screens.pairing

import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.clipvault.android.core.Constants
import com.clipvault.android.data.local.PairingConfig
import com.clipvault.android.data.repository.SyncRepository
import com.clipvault.android.network.PairingQrPayload
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import java.util.UUID

class PairingViewModel(private val repository: SyncRepository) : ViewModel() {
    private val json = Json { ignoreUnknownKeys = true }

    private val _statusMessage = MutableStateFlow<String?>(null)
    val statusMessage: StateFlow<String?> = _statusMessage.asStateFlow()

    private val _pairedSuccess = MutableStateFlow(false)
    val pairedSuccess: StateFlow<Boolean> = _pairedSuccess.asStateFlow()

    fun handleQrRawValue(raw: String) {
        if (_pairedSuccess.value) return
        viewModelScope.launch {
            try {
                val payload = json.decodeFromString<PairingQrPayload>(raw.trim())
                val config = PairingConfig(
                    deviceId = payload.deviceId,
                    deviceName = payload.deviceName,
                    hosts = payload.hosts,
                    port = payload.port,
                    token = payload.token,
                )
                repository.preferences.savePairing(config)
                val mac = repository.refreshConnection()
                _statusMessage.value = if (mac != null) {
                    "Connected to ${mac.deviceName}!"
                } else {
                    "Saved pairing for ${payload.deviceName}. Waiting for Wi-Fi / Hotspot."
                }
                _pairedSuccess.value = true
            } catch (e: Exception) {
                _statusMessage.value = "Invalid ClipVault QR code."
            }
        }
    }

    fun pairManually(host: String, portText: String, token: String) {
        val cleanHost = host.trim()
        val cleanToken = token.trim()
        val port = portText.trim().toIntOrNull() ?: Constants.DEFAULT_PORT
        if (cleanHost.isEmpty() || cleanToken.isEmpty()) {
            _statusMessage.value = "Enter both IP address and pairing token."
            return
        }

        viewModelScope.launch {
            val config = PairingConfig(
                deviceId = UUID.randomUUID().toString(),
                deviceName = "Mac",
                hosts = listOf(cleanHost),
                port = port,
                token = cleanToken,
                lastActiveHost = cleanHost,
            )
            repository.preferences.savePairing(config)
            val mac = repository.refreshConnection()
            _statusMessage.value = if (mac != null) {
                "Connected to ${mac.deviceName}!"
            } else {
                "Saved. Make sure both devices share Wi-Fi or Hotspot."
            }
            _pairedSuccess.value = true
        }
    }

    class Factory(private val repository: SyncRepository) : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T = PairingViewModel(repository) as T
    }
}
