package com.clipvault.android.ui.screens.home

import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.clipvault.android.data.local.ClipLogEntity
import com.clipvault.android.data.local.PairingConfig
import com.clipvault.android.data.repository.ConnectionState
import com.clipvault.android.data.repository.SyncRepository
import com.clipvault.android.updater.AppUpdater
import com.clipvault.android.updater.GitHubRelease
import com.clipvault.android.updater.UpdateStatus
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import java.io.File

class HomeViewModel(
    private val repository: SyncRepository,
    private val updater: AppUpdater,
) : ViewModel() {
    val connectionState: StateFlow<ConnectionState> = repository.connectionState
    val updateStatus: StateFlow<UpdateStatus> = updater.status
    val pairingConfig: StateFlow<PairingConfig?> = repository.pairingConfigFlow
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), null)
    val recentLogs: StateFlow<List<ClipLogEntity>> = repository.recentLogsFlow
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), emptyList())

    fun reconnectAndFlush() {
        viewModelScope.launch {
            repository.refreshConnection()
            repository.flushPendingQueue()
        }
    }

    fun sendQuickText(text: String) {
        viewModelScope.launch {
            repository.sendText(text, source = "manual")
        }
    }

    fun unpair() {
        viewModelScope.launch {
            repository.preferences.clearPairing()
            repository.refreshConnection()
        }
    }

    fun installUpdate(release: GitHubRelease) {
        viewModelScope.launch {
            updater.downloadAndInstall(release)
        }
    }

    fun relaunchInstaller(apkFile: File) {
        updater.launchInstaller(apkFile)
    }

    class Factory(
        private val repository: SyncRepository,
        private val updater: AppUpdater,
    ) : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T =
            HomeViewModel(repository, updater) as T
    }
}
