package com.clipvault.android.service

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.Toast
import com.clipvault.android.ClipVaultApp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * Handles Android Share Sheet (`ACTION_SEND`) for plain text and images.
 */
class ShareReceiverActivity : Activity() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val app = application as ClipVaultApp
        val action = intent?.action
        val type = intent?.type.orEmpty()

        if (action == Intent.ACTION_SEND) {
            scope.launch {
                val ok = when {
                    type.startsWith("image/") -> {
                        val uri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                        } else {
                            @Suppress("DEPRECATION")
                            intent.getParcelableExtra(Intent.EXTRA_STREAM)
                        }
                        if (uri != null) app.syncRepository.sendImage(uri, source = "share") else false
                    }
                    type == "text/plain" -> {
                        val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)
                        if (!sharedText.isNullOrBlank()) {
                            app.syncRepository.sendText(sharedText, source = "share")
                        } else {
                            false
                        }
                    }
                    else -> false
                }

                if (!ok) {
                    UploadWorker.enqueueFlush(applicationContext)
                }

                runOnUiThread {
                    Toast.makeText(
                        applicationContext,
                        if (ok) "Sent to ClipVault" else "Queued for Mac sync",
                        Toast.LENGTH_SHORT,
                    ).show()
                    finish()
                }
            }
        } else {
            finish()
        }
    }
}
