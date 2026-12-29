package com.clipvault.android

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import com.clipvault.android.core.Constants
import com.clipvault.android.data.local.AppDatabase
import com.clipvault.android.data.local.SyncPreferences
import com.clipvault.android.data.repository.SyncRepository
import com.clipvault.android.network.MacDiscovery
import com.clipvault.android.network.SyncApiClient
import com.clipvault.android.updater.AppUpdater

class ClipVaultApp : Application() {
    lateinit var preferences: SyncPreferences
        private set
    lateinit var database: AppDatabase
        private set
    lateinit var apiClient: SyncApiClient
        private set
    lateinit var macDiscovery: MacDiscovery
        private set
    lateinit var syncRepository: SyncRepository
        private set
    lateinit var appUpdater: AppUpdater
        private set

    override fun onCreate() {
        super.onCreate()
        preferences = SyncPreferences(this)
        database = AppDatabase.getInstance(this)
        apiClient = SyncApiClient()
        macDiscovery = MacDiscovery(this, apiClient)
        syncRepository = SyncRepository(
            context = this,
            preferences = preferences,
            database = database,
            apiClient = apiClient,
            discovery = macDiscovery,
        )
        appUpdater = AppUpdater(this)
        createNotificationChannel()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                Constants.NOTIFICATION_CHANNEL_ID,
                getString(R.string.notification_channel_sync),
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = getString(R.string.notification_channel_sync_desc)
                setShowBadge(false)
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }
}
