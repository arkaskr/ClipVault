package com.clipvault.android.updater

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

@Serializable
data class GitHubRelease(
    @SerialName("tag_name") val tagName: String,
    val name: String? = null,
    @SerialName("html_url") val htmlUrl: String = "",
    val draft: Boolean = false,
    val prerelease: Boolean = false,
    val assets: List<Asset> = emptyList(),
) {
    @Serializable
    data class Asset(
        val name: String,
        val size: Long = 0L,
        val digest: String? = null,
        @SerialName("browser_download_url") val browserDownloadUrl: String,
    )

    val versionString: String
        get() = tagName.trim().removePrefix("v").removePrefix("V")

    val preferredApkAsset: Asset?
        get() {
            val apks = assets.filter { it.name.lowercase().endsWith(".apk") }
            return apks.firstOrNull { it.name.contains("release", ignoreCase = true) }
                ?: apks.firstOrNull { it.name.contains("universal", ignoreCase = true) }
                ?: apks.firstOrNull()
        }
}

sealed interface UpdateStatus {
    data object Idle : UpdateStatus
    data object Checking : UpdateStatus
    data object UpToDate : UpdateStatus
    data class UpdateAvailable(val release: GitHubRelease) : UpdateStatus
    data class Downloading(val version: String, val progress: Float) : UpdateStatus
    data class ReadyToInstall(val version: String, val apkFile: File) : UpdateStatus
    data class Failed(val message: String) : UpdateStatus
}

/**
 * Checks GitHub Releases for newer Android APK versions, verifies SHA-256 when provided,
 * and launches Android's native package installer via FileProvider.
 */
class AppUpdater(private val context: Context) {
    private val json = Json { ignoreUnknownKeys = true }
    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .build()

    private val _status = MutableStateFlow<UpdateStatus>(UpdateStatus.Idle)
    val status: StateFlow<UpdateStatus> = _status.asStateFlow()

    private var cachedETag: String? = null
    private var cachedRelease: GitHubRelease? = null

    val currentVersionString: String
        get() = try {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(
                    context.packageName,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(context.packageName, 0)
            }
            info.versionName ?: "1.0.0"
        } catch (_: Exception) {
            "1.0.0"
        }

    suspend fun checkForUpdates(silent: Boolean = false) {
        val current = _status.value
        if (current is UpdateStatus.Checking || current is UpdateStatus.Downloading) return

        val previousAvailable = (current as? UpdateStatus.UpdateAvailable)?.release
        if (!silent || current is UpdateStatus.Idle) {
            _status.value = UpdateStatus.Checking
        }

        try {
            val release = fetchLatestRelease()
            if (isNewerRelease(release) && release.preferredApkAsset != null) {
                _status.value = UpdateStatus.UpdateAvailable(release)
            } else {
                _status.value = UpdateStatus.UpToDate
            }
        } catch (e: Exception) {
            if (silent) {
                _status.value = if (previousAvailable != null) {
                    UpdateStatus.UpdateAvailable(previousAvailable)
                } else {
                    UpdateStatus.Idle
                }
            } else {
                _status.value = UpdateStatus.Failed(e.message ?: "Update check failed.")
            }
        }
    }

    suspend fun downloadAndInstall(release: GitHubRelease) {
        val asset = release.preferredApkAsset ?: run {
            _status.value = UpdateStatus.Failed("No APK asset found in latest release.")
            return
        }

        _status.value = UpdateStatus.Downloading(release.versionString, 0f)

        try {
            val apkFile = downloadApk(asset, release.versionString)
            _status.value = UpdateStatus.ReadyToInstall(release.versionString, apkFile)
            launchInstaller(apkFile)
        } catch (e: Exception) {
            _status.value = UpdateStatus.Failed(e.message ?: "Download failed.")
        }
    }

    fun launchInstaller(apkFile: File): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !context.packageManager.canRequestPackageInstalls()
        ) {
            val settingsIntent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                data = Uri.parse("package:${context.packageName}")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(settingsIntent)
            return false
        }

        val apkUri = FileProvider.getUriForFile(
            context,
            "${context.packageName}.fileprovider",
            apkFile,
        )

        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(installIntent)
        return true
    }

    private suspend fun fetchLatestRelease(): GitHubRelease = withContext(Dispatchers.IO) {
        val requestBuilder = Request.Builder()
            .url(LATEST_RELEASE_URL)
            .header("Accept", "application/vnd.github+json")
            .header("User-Agent", "ClipVault-Android/$currentVersionString")

        cachedETag?.let { requestBuilder.header("If-None-Match", it) }

        client.newCall(requestBuilder.build()).execute().use { response ->
            if (response.code == 304 && cachedRelease != null) {
                return@withContext cachedRelease!!
            }
            if (!response.isSuccessful) {
                throw IllegalStateException("GitHub returned HTTP ${response.code}")
            }
            val body = response.body?.string() ?: throw IllegalStateException("Empty response")
            val parsed = json.decodeFromString<GitHubRelease>(body)
            response.header("ETag")?.let { cachedETag = it }
            cachedRelease = parsed
            parsed
        }
    }

    private suspend fun downloadApk(asset: GitHubRelease.Asset, version: String): File =
        withContext(Dispatchers.IO) {
            val updatesDir = File(context.cacheDir, "updates").apply { mkdirs() }
            updatesDir.listFiles()?.forEach { it.delete() }
            val targetFile = File(updatesDir, asset.name)

            val request = Request.Builder()
                .url(asset.browserDownloadUrl)
                .header("User-Agent", "ClipVault-Android/$currentVersionString")
                .build()

            client.newCall(request).execute().use { response ->
                if (!response.isSuccessful) {
                    throw IllegalStateException("Download failed (HTTP ${response.code})")
                }
                val body = response.body ?: throw IllegalStateException("Empty APK download")
                val totalBytes = if (body.contentLength() > 0) body.contentLength() else asset.size
                var readBytes = 0L

                val hasher = MessageDigest.getInstance("SHA-256")
                targetFile.outputStream().use { out ->
                    body.byteStream().use { input ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            val count = input.read(buffer)
                            if (count == -1) break
                            out.write(buffer, 0, count)
                            hasher.update(buffer, 0, count)
                            readBytes += count
                            if (totalBytes > 0) {
                                _status.value = UpdateStatus.Downloading(
                                    version = version,
                                    progress = (readBytes.toFloat() / totalBytes.toFloat()).coerceIn(0f, 1f),
                                )
                            }
                        }
                    }
                }

                val expectedDigest = asset.digest
                if (expectedDigest != null && expectedDigest.lowercase().startsWith("sha256:")) {
                    val expectedHex = expectedDigest.substringAfter(":").lowercase()
                    val actualHex = hasher.digest().joinToString("") { "%02x".format(it) }
                    if (actualHex != expectedHex) {
                        targetFile.delete()
                        throw IllegalStateException("Downloaded APK failed SHA-256 verification.")
                    }
                }
            }

            targetFile
        }

    private fun isNewerRelease(release: GitHubRelease): Boolean {
        if (release.draft || release.prerelease) return false
        val remote = parseSemVer(release.tagName) ?: return false
        val local = parseSemVer(currentVersionString) ?: return false
        return compareSemVer(remote, local) > 0
    }

    private fun parseSemVer(raw: String): List<Int>? {
        val core = raw.trim()
            .removePrefix("v")
            .removePrefix("V")
            .substringBefore("-")
        val parts = core.split(".")
        if (parts.isEmpty()) return null
        return parts.map { it.toIntOrNull() ?: return null }
    }

    private fun compareSemVer(a: List<Int>, b: List<Int>): Int {
        val count = maxOf(a.size, b.size)
        for (i in 0 until count) {
            val left = a.getOrElse(i) { 0 }
            val right = b.getOrElse(i) { 0 }
            if (left != right) return left.compareTo(right)
        }
        return 0
    }

    companion object {
        private const val LATEST_RELEASE_URL =
            "https://api.github.com/repos/arkaskr/ClipVault/releases/latest"
    }
}
