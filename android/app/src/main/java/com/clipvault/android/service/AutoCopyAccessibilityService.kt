package com.clipvault.android.service

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.view.accessibility.AccessibilityEvent
import com.clipvault.android.ClipVaultApp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * Optional Tier-2 helper (off by default). When enabled by the user in Settings,
 * listens for copy-related UI events and briefly triggers clipboard capture.
 */
class AutoCopyAccessibilityService : AccessibilityService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var lastTriggerMs = 0L

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        val now = System.currentTimeMillis()
        if (now - lastTriggerMs < 1500L) return

        val joined = event.text.joinToString(" ").lowercase()
        val looksLikeCopyEvent = joined.contains("copied") || joined.contains("copy")
        if (!looksLikeCopyEvent) return

        val app = application as? ClipVaultApp ?: return
        scope.launch {
            val settings = app.preferences.getSettings()
            if (!settings.syncEnabled || !settings.autoCopyAccessibility) return@launch

            lastTriggerMs = now
            val captureIntent = Intent(this@AutoCopyAccessibilityService, ClipboardCaptureActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            startActivity(captureIntent)
        }
    }

    override fun onInterrupt() = Unit
}
