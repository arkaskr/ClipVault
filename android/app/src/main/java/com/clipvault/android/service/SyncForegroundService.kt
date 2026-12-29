package com.clipvault.android.service

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.clipvault.android.ClipVaultApp
import com.clipvault.android.MainActivity
import com.clipvault.android.R
import com.clipvault.android.core.Constants
import com.clipvault.android.data.repository.ConnectionState
import com.clipvault.android.network.NetworkWatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

class SyncForegroundService : Service() {
    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private lateinit var app: ClipVaultApp
    private var networkWatcher: NetworkWatcher? = null
    private var mediaWatcher: MediaWatcher? = null

    override fun onCreate() {
        super.onCreate()
        app = application as ClipVaultApp

        startForegroundCompat(buildNotification("Waiting for Mac..."))

        networkWatcher = NetworkWatcher(
            context = this,
            onNetworkAvailable = {
                serviceScope.launch {
                    val mac = app.syncRepository.refreshConnection()
                    if (mac != null) {
                        app.syncRepository.flushPendingQueue()
                    }
                }
            },
            onNetworkLost = {
                serviceScope.launch {
                    app.syncRepository.refreshConnection()
                }
            },
        ).also { it.start() }

        mediaWatcher = MediaWatcher(
            context = this,
            preferences = app.preferences,
            scope = serviceScope,
            onImageDetected = { uri, source ->
                val sent = app.syncRepository.sendImage(uri, source)
                if (!sent) {
                    UploadWorker.enqueueFlush(this@SyncForegroundService)
                }
            },
        ).also { it.start() }

        serviceScope.launch {
            app.syncRepository.connectionState.collectLatest { state ->
                val subtitle = when (state) {
                    is ConnectionState.Connected -> "Connected · ${state.macName}"
                    ConnectionState.Searching -> "Looking for Mac..."
                    ConnectionState.Disconnected -> "Waiting for Wi-Fi / Hotspot"
                    ConnectionState.Unpaired -> "Open app to pair with Mac"
                }
                updateNotification(subtitle)
            }
        }

        serviceScope.launch {
            app.syncRepository.refreshConnection()
            app.syncRepository.flushPendingQueue()
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            Constants.ACTION_STOP_SYNC -> {
                stopSelf()
                return START_NOT_STICKY
            }
            Constants.ACTION_RETRY_QUEUE -> {
                serviceScope.launch {
                    app.syncRepository.flushPendingQueue()
                }
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        mediaWatcher?.stop()
        networkWatcher?.stop()
        serviceScope.cancel()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                Constants.NOTIFICATION_ID_SYNC,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(Constants.NOTIFICATION_ID_SYNC, notification)
        }
    }

    private fun updateNotification(contentText: String) {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        manager.notify(Constants.NOTIFICATION_ID_SYNC, buildNotification(contentText))
    }

    private fun buildNotification(contentText: String): Notification {
        val openAppIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val sendClipboardIntent = PendingIntent.getActivity(
            this,
            1,
            Intent(this, ClipboardCaptureActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, Constants.NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification_clip)
            .setContentTitle(getString(R.string.app_name))
            .setContentText(contentText)
            .setOngoing(true)
            .setSilent(true)
            .setContentIntent(openAppIntent)
            .addAction(
                android.R.drawable.ic_menu_send,
                getString(R.string.notification_action_send_clipboard),
                sendClipboardIntent,
            )
            .build()
    }

    companion object {
        fun start(context: Context) {
            val intent = Intent(context, SyncForegroundService::class.java).apply {
                action = Constants.ACTION_START_SYNC
            }
            ContextCompat.startForegroundService(context, intent)
        }

        fun stop(context: Context) {
            val intent = Intent(context, SyncForegroundService::class.java).apply {
                action = Constants.ACTION_STOP_SYNC
            }
            context.startService(intent)
        }
    }
}
