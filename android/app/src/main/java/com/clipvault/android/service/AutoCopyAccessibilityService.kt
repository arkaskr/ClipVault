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
 * watches for Copy button clicks / clipboard confirmation banners and briefly triggers
 * `ClipboardCaptureActivity` to read and sync the copied text to Mac.
 */
class AutoCopyAccessibilityService : AccessibilityService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var lastTriggerMs = 0L

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (event == null) return
        val now = System.currentTimeMillis()
        if (now - lastTriggerMs < 1200L) return

        val textJoined = event.text.joinToString(" ").lowercase()
        val contentDesc = event.contentDescription?.toString()?.lowercase().orEmpty()
        val combined = "$textJoined $contentDesc"

        val looksLikeCopyEvent =
            combined.contains("copied") ||
                combined.contains("copy") ||
                combined.contains("clipboard")

        if (!looksLikeCopyEvent) return

        val app = application as? ClipVaultApp ?: return
        scope.launch {
            val settings = app.preferences.getSettings()
            if (!settings.syncEnabled || !settings.autoCopyAccessibility) return@launch

            lastTriggerMs = now
            val captureIntent = Intent(
                this@AutoCopyAccessibilityService,
                ClipboardCaptureActivity::class.java,
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            startActivity(captureIntent)
        }
    }

    override fun onInterrupt() = Unit
}
