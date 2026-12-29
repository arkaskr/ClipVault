package com.clipvault.android

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.lifecycle.lifecycleScope
import com.clipvault.android.service.ClipboardCaptureActivity
import com.clipvault.android.service.SyncForegroundService
import com.clipvault.android.ui.navigation.AppNavGraph
import com.clipvault.android.ui.theme.ClipVaultTheme
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val permissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) {
        startSyncIfEnabled()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = application as ClipVaultApp

        requestRuntimePermissionsIfNeeded()
        startSyncIfEnabled()
        lifecycleScope.launch {
            app.appUpdater.checkForUpdates(silent = true)
        }

        setContent {
            ClipVaultTheme {
                AppNavGraph(
                    repository = app.syncRepository,
                    updater = app.appUpdater,
                    onSendCurrentClipboard = {
                        startActivity(Intent(this, ClipboardCaptureActivity::class.java))
                    },
                )
            }
        }
    }

    private fun requestRuntimePermissionsIfNeeded() {
        val needed = buildList {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                add(Manifest.permission.POST_NOTIFICATIONS)
                add(Manifest.permission.READ_MEDIA_IMAGES)
            } else {
                add(Manifest.permission.READ_EXTERNAL_STORAGE)
            }
        }.filter {
            ContextCompat.checkSelfPermission(this, it) != PackageManager.PERMISSION_GRANTED
        }

        if (needed.isNotEmpty()) {
            permissionLauncher.launch(needed.toTypedArray())
        }
    }

    private fun startSyncIfEnabled() {
        val app = application as ClipVaultApp
        lifecycleScope.launch {
            if (app.preferences.getSettings().syncEnabled) {
                SyncForegroundService.start(this@MainActivity)
            }
        }
    }
}
