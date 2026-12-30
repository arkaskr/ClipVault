package com.clipvault.android.ui.screens.settings

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.AccessibilityNew
import androidx.compose.material.icons.filled.BatteryChargingFull
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.LinkOff
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.SystemUpdate
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.clipvault.android.service.AutoCopyAccessibilityService
import com.clipvault.android.service.SyncForegroundService
import com.clipvault.android.updater.UpdateStatus

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(
    viewModel: SettingsViewModel,
    onBack: () -> Unit,
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val settings by viewModel.settings.collectAsState()
    val updateStatus by viewModel.updateStatus.collectAsState()

    var accessibilityEnabled by remember { mutableStateOf(isAccessibilityServiceEnabled(context)) }
    var batteryUnrestricted by remember { mutableStateOf(isBatteryUnrestricted(context)) }

    // Refresh live system permission badges when returning from Android Settings.
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                accessibilityEnabled = isAccessibilityServiceEnabled(context)
                batteryUnrestricted = isBatteryUnrestricted(context)
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                ),
                title = { Text("Settings", fontWeight = FontWeight.Bold) },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            // 1. Background & Photos
            SettingsGroup(
                title = "Background & Photos",
                icon = Icons.Default.PhotoLibrary,
                accent = MaterialTheme.colorScheme.primary,
            ) {
                ToggleRow(
                    title = "Background Sync Service",
                    subtitle = "Stay connected over Wi-Fi and hotspot",
                    checked = settings.syncEnabled,
                    onCheckedChange = { enabled ->
                        viewModel.setSyncEnabled(enabled)
                        if (enabled) {
                            SyncForegroundService.start(context)
                        } else {
                            SyncForegroundService.stop(context)
                        }
                    },
                )
                HorizontalDivider(modifier = Modifier.padding(vertical = 4.dp))
                ToggleRow(
                    title = "Auto-sync Screenshots",
                    subtitle = "Send new screenshots automatically",
                    checked = settings.autoSyncScreenshots,
                    onCheckedChange = viewModel::setAutoSyncScreenshots,
                )
                HorizontalDivider(modifier = Modifier.padding(vertical = 4.dp))
                ToggleRow(
                    title = "Auto-sync Camera Photos",
                    subtitle = "Send newly taken photos automatically",
                    checked = settings.autoSyncCamera,
                    onCheckedChange = viewModel::setAutoSyncCamera,
                )
                HorizontalDivider(modifier = Modifier.padding(vertical = 4.dp))
                ToggleRow(
                    title = "Compress Large Photos",
                    subtitle = "Resize above 2048px for faster transfers",
                    checked = settings.compressLargePhotos,
                    onCheckedChange = viewModel::setCompressLargePhotos,
                )
            }

            // 2. Auto-Copy (Accessibility) — dedicated card with step-by-step setup guide
            SettingsGroup(
                title = "Auto-Copy (Accessibility)",
                icon = Icons.Default.AccessibilityNew,
                accent = Color(0xFF0EA5E9),
                badgeText = if (accessibilityEnabled) "Active" else "Setup needed",
                badgeColor = if (accessibilityEnabled) Color(0xFF16A34A) else Color(0xFFF59E0B),
            ) {
                ToggleRow(
                    title = "Auto-send copied text",
                    subtitle = "Detect Copy events and sync text to your Mac with 0 taps",
                    checked = settings.autoCopyAccessibility,
                    onCheckedChange = viewModel::setAutoCopyAccessibility,
                )

                HorizontalDivider(modifier = Modifier.padding(vertical = 6.dp))

                Text(
                    text = "How to enable Accessibility",
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.SemiBold,
                )

                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(
                            color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.45f),
                            shape = RoundedCornerShape(12.dp),
                        )
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    GuideStep(
                        number = "1",
                        title = "Allow Restricted Settings (Android 13+)",
                        description = "If ClipVault is missing or greyed out in Accessibility, tap \"Open App Info\" → tap the ⋮ (3 dots) at the top-right → tap \"Allow restricted settings\".",
                    )
                    GuideStep(
                        number = "2",
                        title = "Open Accessibility Settings",
                        description = "Tap \"Open Accessibility\" below, then open \"Downloaded apps\" or \"Installed apps\" and select ClipVault.",
                    )
                    GuideStep(
                        number = "3",
                        title = "Turn on ClipVault",
                        description = "Toggle \"Use ClipVault\" ON and confirm Allow. Come back here — the badge above will turn green (Active).",
                    )
                }

                Spacer(modifier = Modifier.height(4.dp))

                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    OutlinedButton(
                        onClick = { openAppInfo(context) },
                        modifier = Modifier.weight(1f),
                        shape = RoundedCornerShape(10.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Default.Info,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp),
                        )
                        Spacer(modifier = Modifier.width(6.dp))
                        Text("App Info")
                    }
                    Button(
                        onClick = {
                            context.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                        },
                        modifier = Modifier.weight(1f),
                        shape = RoundedCornerShape(10.dp),
                    ) {
                        Text("Accessibility")
                    }
                }
            }

            // 3. Battery Optimization — dedicated card
            SettingsGroup(
                title = "Battery Optimization",
                icon = Icons.Default.BatteryChargingFull,
                accent = Color(0xFF16A34A),
                badgeText = if (batteryUnrestricted) "Unrestricted" else "Optimized",
                badgeColor = if (batteryUnrestricted) Color(0xFF16A34A) else Color(0xFFF59E0B),
            ) {
                Text(
                    text = if (batteryUnrestricted) {
                        "ClipVault is allowed to run freely in the background so screenshots, photos, and copied text sync without interruption."
                    } else {
                        "Android may pause ClipVault in the background to save battery. Set it to Unrestricted so hotspot and Wi-Fi sync stay reliable."
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )

                Spacer(modifier = Modifier.height(4.dp))

                Button(
                    onClick = { openBatterySettings(context) },
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(10.dp),
                ) {
                    Text(
                        if (batteryUnrestricted) "Manage Battery Setting" else "Allow Background Running"
                    )
                }
            }

            // 4. App Updates
            SettingsGroup(
                title = "Updates",
                icon = Icons.Default.SystemUpdate,
                accent = Color(0xFF6366F1),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = "Version ${viewModel.currentVersion}",
                            style = MaterialTheme.typography.bodyLarge,
                            fontWeight = FontWeight.Medium,
                        )
                        Text(
                            text = when (val status = updateStatus) {
                                UpdateStatus.Idle -> "Checks GitHub Releases automatically"
                                UpdateStatus.Checking -> "Checking GitHub Releases..."
                                UpdateStatus.UpToDate -> "You're up to date"
                                is UpdateStatus.UpdateAvailable -> "v${status.release.versionString} available"
                                is UpdateStatus.Downloading -> "Downloading v${status.version} (${(status.progress * 100).toInt()}%)"
                                is UpdateStatus.ReadyToInstall -> "v${status.version} ready to install"
                                is UpdateStatus.Failed -> status.message
                            },
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }

                    when (val status = updateStatus) {
                        is UpdateStatus.UpdateAvailable -> {
                            Button(onClick = { viewModel.installUpdate(status.release) }) {
                                Text("Install")
                            }
                        }
                        is UpdateStatus.ReadyToInstall -> {
                            Button(onClick = { viewModel.relaunchInstaller(status.apkFile) }) {
                                Text("Install")
                            }
                        }
                        is UpdateStatus.Downloading -> Unit
                        else -> {
                            OutlinedButton(
                                onClick = { viewModel.checkForUpdates() },
                                enabled = updateStatus !is UpdateStatus.Checking,
                            ) {
                                Text(if (updateStatus is UpdateStatus.Checking) "Checking..." else "Check Now")
                            }
                        }
                    }
                }

                if (updateStatus is UpdateStatus.Downloading) {
                    LinearProgressIndicator(
                        progress = { (updateStatus as UpdateStatus.Downloading).progress },
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(top = 8.dp),
                    )
                }
            }

            // 5. History & Pairing
            SettingsGroup(
                title = "History & Pairing",
                icon = Icons.Default.DeleteOutline,
                accent = Color(0xFFEF4444),
            ) {
                OutlinedButton(
                    onClick = { viewModel.clearLogs() },
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(10.dp),
                ) {
                    Text("Clear Sync History")
                }
                OutlinedButton(
                    onClick = { viewModel.unpair() },
                    colors = ButtonDefaults.outlinedButtonColors(
                        contentColor = MaterialTheme.colorScheme.error,
                    ),
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 6.dp),
                    shape = RoundedCornerShape(10.dp),
                ) {
                    Icon(
                        imageVector = Icons.Default.LinkOff,
                        contentDescription = null,
                        modifier = Modifier.size(16.dp),
                    )
                    Spacer(modifier = Modifier.width(6.dp))
                    Text("Unpair Mac")
                }
            }

            Spacer(modifier = Modifier.height(12.dp))
        }
    }
}

@Composable
private fun SettingsGroup(
    title: String,
    icon: ImageVector,
    accent: Color,
    badgeText: String? = null,
    badgeColor: Color? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(24.dp)
                    .background(accent.copy(alpha = 0.14f), RoundedCornerShape(7.dp)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = accent,
                    modifier = Modifier.size(15.dp),
                )
            }
            Text(
                text = title,
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.weight(1f),
            )
            if (badgeText != null && badgeColor != null) {
                Box(
                    modifier = Modifier
                        .background(
                            color = badgeColor.copy(alpha = 0.14f),
                            shape = RoundedCornerShape(999.dp),
                        )
                        .padding(horizontal = 9.dp, vertical = 3.dp),
                ) {
                    Text(
                        text = badgeText,
                        style = MaterialTheme.typography.labelSmall,
                        fontWeight = FontWeight.SemiBold,
                        color = badgeColor,
                    )
                }
            }
        }

        Card(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(16.dp),
            colors = CardDefaults.cardColors(
                containerColor = MaterialTheme.colorScheme.surface,
            ),
            elevation = CardDefaults.cardElevation(defaultElevation = 1.dp),
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
                content = content,
            )
        }
    }
}

@Composable
private fun GuideStep(
    number: String,
    title: String,
    description: String,
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.Top,
    ) {
        Box(
            modifier = Modifier
                .size(22.dp)
                .background(
                    color = MaterialTheme.colorScheme.primary,
                    shape = CircleShape,
                ),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = number,
                style = MaterialTheme.typography.labelSmall,
                fontWeight = FontWeight.Bold,
                color = Color.White,
            )
        }
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = title,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold,
            )
            Text(
                text = description,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun ToggleRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = MaterialTheme.typography.bodyLarge,
                fontWeight = FontWeight.Medium,
            )
            Text(
                text = subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Switch(checked = checked, onCheckedChange = onCheckedChange)
    }
}

private fun isAccessibilityServiceEnabled(context: Context): Boolean {
    return try {
        val expectedComponent = ComponentName(context, AutoCopyAccessibilityService::class.java)
        val enabledServices = Settings.Secure.getString(
            context.contentResolver,
            Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
        ) ?: return false
        enabledServices.split(":").any { entry ->
            val component = ComponentName.unflattenFromString(entry)
            component != null && component == expectedComponent
        }
    } catch (_: Exception) {
        false
    }
}

private fun isBatteryUnrestricted(context: Context): Boolean {
    return try {
        val powerManager = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        powerManager?.isIgnoringBatteryOptimizations(context.packageName) ?: false
    } catch (_: Exception) {
        false
    }
}

private fun openAppInfo(context: Context) {
    val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
        data = Uri.parse("package:${context.packageName}")
    }
    context.startActivity(intent)
}

private fun openBatterySettings(context: Context) {
    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
        data = Uri.parse("package:${context.packageName}")
    }
    try {
        context.startActivity(intent)
    } catch (_: Exception) {
        context.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
    }
}
