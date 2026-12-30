package com.clipvault.android.service

import android.app.Activity
import android.content.ClipboardManager
import android.content.Context
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.View
import android.widget.Toast
import com.clipvault.android.ClipVaultApp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * Transparent activity that briefly acquires window focus so Android 10+ permits
 * reading `ClipboardManager.primaryClip`, sends it to Mac, and immediately finishes.
 */
class ClipboardCaptureActivity : Activity() {
    private var captured = false
    private val mainHandler = Handler(Looper.getMainLooper())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Ensure the window has a concrete view so Android 12+ reliably grants focus.
        setContentView(View(this))
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || captured) return
        captured = true

        // Short delay lets Android finalize focus grant so getPrimaryClip() is non-null.
        mainHandler.postDelayed({ readAndSendClipboard(attemptsLeft = 2) }, 80L)
    }

    private fun readAndSendClipboard(attemptsLeft: Int) {
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        val clip = clipboard?.primaryClip
        if (clip == null || clip.itemCount == 0) {
            if (attemptsLeft > 0) {
                mainHandler.postDelayed({ readAndSendClipboard(attemptsLeft - 1) }, 120L)
                return
            }
            showToast("Clipboard is empty or blocked by Android")
            finish()
            return
        }

        val item = clip.getItemAt(0)
        val text = item.coerceToText(this)?.toString()
        val imageUri = item.uri
        val app = application as ClipVaultApp

        scope.launch {
            val ok = when {
                imageUri != null && contentResolver.getType(imageUri)?.startsWith("image/") == true -> {
                    app.syncRepository.sendImage(imageUri, source = "clipboard")
                }
                !text.isNullOrBlank() -> {
                    app.syncRepository.sendText(text, source = "clipboard")
                }
                else -> false
            }

            if (!ok) {
                UploadWorker.enqueueFlush(applicationContext)
            }

            runOnUiThread {
                showToast(if (ok) "Sent to ClipVault" else "Queued for Mac sync")
                finish()
            }
        }
    }

    private fun showToast(message: String) {
        Toast.makeText(applicationContext, message, Toast.LENGTH_SHORT).show()
    }
}
