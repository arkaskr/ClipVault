package com.clipvault.android.ui.screens.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.clipvault.android.data.local.SyncSettings
import com.clipvault.android.data.repository.SyncRepository
import com.clipvault.android.updater.AppUpdater
import com.clipvault.android.updater.GitHubRelease
import com.clipvault.android.updater.UpdateStatus
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import java.io.File

class SettingsViewModel(
    private val repository: SyncRepository,
    private val updater: AppUpdater,
) : ViewModel() {
    val settings: StateFlow<SyncSettings> = repository.settingsFlow
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), SyncSettings())

    val updateStatus: StateFlow<UpdateStatus> = updater.status
    val currentVersion: String get() = updater.currentVersionString

    fun setSyncEnabled(enabled: Boolean) = viewModelScope.launch {
        repository.preferences.setSyncEnabled(enabled)
    }

    fun setAutoSyncScreenshots(enabled: Boolean) = viewModelScope.launch {
        repository.preferences.setAutoSyncScreenshots(enabled)
    }

    fun setAutoSyncCamera(enabled: Boolean) = viewModelScope.launch {
        repository.preferences.setAutoSyncCamera(enabled)
    }

    fun setCompressLargePhotos(enabled: Boolean) = viewModelScope.launch {
        repository.preferences.setCompressLargePhotos(enabled)
    }

    fun setAutoCopyAccessibility(enabled: Boolean) = viewModelScope.launch {
        repository.preferences.setAutoCopyAccessibility(enabled)
    }

    fun checkForUpdates() = viewModelScope.launch {
        updater.checkForUpdates(silent = false)
    }

    fun installUpdate(release: GitHubRelease) = viewModelScope.launch {
        updater.downloadAndInstall(release)
    }

    fun relaunchInstaller(apkFile: File) {
        updater.launchInstaller(apkFile)
    }

    fun unpair() = viewModelScope.launch {
        repository.preferences.clearPairing()
        repository.refreshConnection()
    }

    fun clearLogs() = viewModelScope.launch {
        repository.clearLogs()
    }

    class Factory(
        private val repository: SyncRepository,
        private val updater: AppUpdater,
    ) : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T =
            SettingsViewModel(repository, updater) as T
    }
}
