package com.clipvault.android.ui.screens.settings

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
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
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.clipvault.android.service.SyncForegroundService
import com.clipvault.android.updater.UpdateStatus

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(
    viewModel: SettingsViewModel,
    onBack: () -> Unit,
) {
    val context = LocalContext.current
    val settings by viewModel.settings.collectAsState()
    val updateStatus by viewModel.updateStatus.collectAsState()

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = MaterialTheme.colorScheme.background,
                ),
                title = { Text("Sync Settings", fontWeight = FontWeight.SemiBold) },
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
            SettingsGroup(title = "Background & Photos") {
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

            SettingsGroup(title = "Updates") {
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

            SettingsGroup(title = "Optional Auto-Copy & Battery") {
                ToggleRow(
                    title = "Auto-copy via Accessibility",
                    subtitle = "Experimental zero-tap text capture",
                    checked = settings.autoCopyAccessibility,
                    onCheckedChange = viewModel::setAutoCopyAccessibility,
                )
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    OutlinedButton(
                        onClick = {
                            context.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                        },
                        modifier = Modifier.weight(1f),
                    ) {
                        Text("Accessibility")
                    }
                    OutlinedButton(
                        onClick = {
                            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                data = Uri.parse("package:${context.packageName}")
                            }
                            try {
                                context.startActivity(intent)
                            } catch (_: Exception) {
                                context.startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                            }
                        },
                        modifier = Modifier.weight(1f),
                    ) {
                        Text("Battery")
                    }
                }
            }

            SettingsGroup(title = "History & Pairing") {
                OutlinedButton(
                    onClick = { viewModel.clearLogs() },
                    modifier = Modifier.fillMaxWidth(),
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
                ) {
                    Text("Unpair Mac")
                }
            }
        }
    }
}

@Composable
private fun SettingsGroup(
    title: String,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(
            text = title,
            style = MaterialTheme.typography.labelLarge,
            fontWeight = FontWeight.SemiBold,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 4.dp),
        )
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
